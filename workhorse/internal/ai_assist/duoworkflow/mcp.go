package duoworkflow

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"maps"
	"net/http"
	"reflect"
	"slices"
	"time"

	"gitlab.com/gitlab-org/gitlab/workhorse/internal/api"
	"gitlab.com/gitlab-org/gitlab/workhorse/internal/log"
	"gitlab.com/gitlab-org/gitlab/workhorse/internal/secret"
	"gitlab.com/gitlab-org/gitlab/workhorse/internal/transport"

	pb "gitlab.com/gitlab-org/modelops/applied-ml/code-suggestions/ai-assist/clients/gopb/contract"

	"github.com/modelcontextprotocol/go-sdk/mcp"
	"google.golang.org/protobuf/proto"
)

const gitlabServerName = "gitlab"
const orbitServerName = "orbit"

// slackServerName is the key Rails gives the Slack MCP server.
const slackServerName = "slack"

const (
	externalMcpMaxIdleConns        = 100
	externalMcpMaxIdleConnsPerHost = 10

	mcpServerSetupTimeout = 10 * time.Second
)

// mcpProtocolVersion predates 2026-07-28 so Connect skips server/discover.
// TODO: remove with https://gitlab.com/gitlab-org/gitlab/-/work_items/627825
const mcpProtocolVersion = "2025-11-25"

// externalMcpTransport is shared by all sessions so idle connections to external
// MCP servers can be reused across sessions. The restricted transport's default of 2
// idle connections in total is sized for a single caller, not a shared pool.
var externalMcpTransport = transport.NewRestrictedTransport(func(t *http.Transport) {
	t.MaxIdleConns = externalMcpMaxIdleConns
	t.MaxIdleConnsPerHost = externalMcpMaxIdleConnsPerHost
})

type serverSession struct {
	name    string
	cfg     api.McpServerConfig
	session *mcp.ClientSession
}

type toolSession struct {
	serverName   string
	originalName string
	session      *mcp.ClientSession
}

type mcpManager interface {
	HasTool(string) bool
	CallTool(context.Context, *pb.Action) (*pb.ClientEvent, error)
	Tools() []*pb.McpTool
	PreApprovedTools() []string
	Close() error
}

type manager struct {
	tools              []*pb.McpTool
	preApprovedTools   []string
	toolSessionsByName map[string]*toolSession
	serverSessions     []*serverSession
}

type roundTripper struct {
	internal bool
	next     http.RoundTripper
	headers  map[string]string
	session  *session
}

type limitedReadCloser struct {
	io.LimitedReader
	closer io.Closer
}

func (lrc *limitedReadCloser) Close() error {
	return lrc.closer.Close()
}

func (t *roundTripper) setWorkflowHeader(r *http.Request) {
	if wfID := t.session.WorkflowID(); wfID != "" {
		r.Header.Set("X-Duo-Workflow-Session-Id", wfID)

		// Rails attributes the call to the workflow through this header, as for RunHTTPRequest
		// actions. Third-party servers must not receive it.
		if t.internal {
			r.Header.Set("X-Gitlab-Duo-Workflow-Id", wfID)
		}
	}
}

func (t *roundTripper) RoundTrip(r *http.Request) (*http.Response, error) {
	for name, value := range t.headers {
		r.Header.Set(name, value)
	}
	r.Header.Set("User-Agent", "GitLab-Workhorse-Mcp-Client")
	t.setWorkflowHeader(r)

	if t.session.forwardedFor != "" {
		r.Header.Set("X-Forwarded-For", t.session.forwardedFor)
	}

	resp, err := t.next.RoundTrip(r)
	if err != nil {
		return resp, err
	}

	if resp.Body != nil {
		resp.Body = &limitedReadCloser{
			LimitedReader: io.LimitedReader{
				R: resp.Body,
				N: ActionResponseBodyLimit,
			},
			closer: resp.Body,
		}
	}

	return resp, err
}

func newMcpManager(rails *api.API, sess *session, servers map[string]api.McpServerConfig, setupTimeout time.Duration) (*manager, error) {
	if len(servers) == 0 {
		return nil, nil
	}

	// Servers are set up concurrently, so the session waits for the slowest
	// server or the setup deadline rather than for all of them in turn.
	// Results are merged in name order to keep the tool list deterministic.
	serverNames := slices.Sorted(maps.Keys(servers))

	ctx := sess.Context()
	var deadline <-chan struct{}
	if setupTimeout > 0 {
		var cancel context.CancelFunc
		ctx, cancel = context.WithTimeout(ctx, setupTimeout)
		defer cancel()
		deadline = ctx.Done()
	}

	results := make([]chan serverSetup, len(serverNames))
	for i, serverName := range serverNames {
		results[i] = make(chan serverSetup, 1)
		go func() {
			// Outside the request goroutine net/http no longer recovers a
			// panic, so one would take down the whole process.
			defer func() {
				if p := recover(); p != nil {
					results[i] <- serverSetup{err: fmt.Errorf("failed to initialize MCP session %s: panic: %v", serverName, p)}
				}
			}()

			results[i] <- setupServer(ctx, rails, sess, serverName, servers[serverName])
		}()
	}

	setups := make([]serverSetup, len(serverNames))
	for i, serverName := range serverNames {
		setup, ok := awaitSetup(results[i], deadline)
		if !ok {
			// go-sdk's cleanup after a timeout can outlast the deadline, so the setup finishes alone.
			go closeAbandonedSetup(results[i])
			setup = serverSetup{err: fmt.Errorf("failed to initialize MCP session %s: %w", serverName, ctx.Err())}
		}
		setups[i] = setup
	}

	manager := &manager{
		toolSessionsByName: make(map[string]*toolSession),
	}

	var errs []error
	for i, setup := range setups {
		if setup.session != nil {
			manager.serverSessions = append(manager.serverSessions, setup.session)
		}

		if setup.err != nil {
			reportMcpInitFailure(sess, serverNames[i], setup.err)
			errs = append(errs, setup.err)
			continue
		}

		errs = append(errs, manager.addTools(setup.session, setup.tools))
	}

	return manager, errors.Join(errs...)
}

// serverSetup is the outcome of connecting to one MCP server and listing its
// tools. session is set whenever the connection succeeded, so it is closed with
// the manager even if listing the tools failed.
type serverSetup struct {
	session *serverSession
	tools   *mcp.ListToolsResult
	err     error
}

// awaitSetup checks result first: after the deadline, select picks at random between them. A nil deadline never passes.
func awaitSetup(result <-chan serverSetup, deadline <-chan struct{}) (serverSetup, bool) {
	select {
	case setup := <-result:
		return setup, true
	default:
	}

	select {
	case setup := <-result:
		return setup, true
	case <-deadline:
		return serverSetup{}, false
	}
}

func closeAbandonedSetup(result <-chan serverSetup) {
	if setup := <-result; setup.session != nil {
		_ = setup.session.session.Close()
	}
}

func setupServer(ctx context.Context, rails *api.API, sess *session, serverName string, serverCfg api.McpServerConfig) serverSetup {
	session, err := buildSession(ctx, rails, sess, serverName, serverCfg)
	if err != nil {
		return serverSetup{err: fmt.Errorf("failed to initialize MCP session %s: %w", serverName, err)}
	}

	tools, err := session.session.ListTools(ctx, &mcp.ListToolsParams{})
	if err != nil {
		return serverSetup{session: session, err: fmt.Errorf("failed to list tools %s: %w", serverName, err)}
	}

	return serverSetup{session: session, tools: tools}
}

func buildSession(ctx context.Context, rails *api.API, sess *session, serverName string, serverCfg api.McpServerConfig) (*serverSession, error) {
	client := mcp.NewClient(&mcp.Implementation{Name: "mcp-client", Version: "v1.0.0"}, nil)

	var t *mcp.StreamableClientTransport

	var endpoint string
	var nextTransport http.RoundTripper

	internalPaths := map[string]string{
		gitlabServerName: "api/v4/mcp",
		orbitServerName:  "api/v4/orbit/mcp",
	}

	path, internal := internalPaths[serverName]
	if internal {
		endpoint = rails.URL.JoinPath(path).String()
		nextTransport = secret.NewRoundTripper(rails.Client.Transport, rails.Version)
	} else {
		endpoint = serverCfg.URL
		nextTransport = externalMcpTransport
	}

	rt := &roundTripper{
		internal: internal,
		next:     nextTransport,
		headers:  serverCfg.Headers,
		session:  sess,
	}

	t = &mcp.StreamableClientTransport{
		Endpoint:   endpoint,
		HTTPClient: &http.Client{Transport: rt},
		// DisableStandaloneSSE must be true because the GitLab MCP server does not support
		// SSE (Server-Sent Events). Without this flag, the client attempts an SSE connection
		// first, which fails and breaks the connection flow.
		// See: https://github.com/modelcontextprotocol/go-sdk/pull/729
		DisableStandaloneSSE: true,
	}

	session, err := client.Connect(ctx, t, &mcp.ClientSessionOptions{ProtocolVersion: mcpProtocolVersion})
	if err != nil {
		return nil, err
	}

	return &serverSession{name: serverName, cfg: serverCfg, session: session}, err
}

func (m *manager) addTools(s *serverSession, toolsResult *mcp.ListToolsResult) error {
	var errs []error

	// If s.cfg.Tools is missing (nil), then all tools are available
	// Otherwise, we filter the list of tools based on the provided value
	allToolsAvailable := true
	var configuredTools []string
	if s.cfg.Tools != nil {
		allToolsAvailable = false
		configuredTools = *s.cfg.Tools
	}

	var preApprovedTools []string
	if s.cfg.PreApprovedTools != nil {
		preApprovedTools = *s.cfg.PreApprovedTools
	}

	for _, tool := range toolsResult.Tools {
		schemaBytes, err := json.Marshal(tool.InputSchema)
		if err != nil {
			errs = append(errs, fmt.Errorf("failed to marshal input schema, server: %s, tool: %s, error: %v", s.name, tool.Name, err))
			continue
		}

		if allToolsAvailable || slices.Contains(configuredTools, tool.Name) {
			prefixedName := s.name + "_" + tool.Name

			mcpTool := &pb.McpTool{
				Name:        prefixedName,
				Description: tool.Description,
				InputSchema: string(schemaBytes),
				Trusted:     proto.Bool(s.cfg.Trusted),
			}

			m.tools = append(m.tools, mcpTool)

			m.toolSessionsByName[prefixedName] = &toolSession{
				serverName:   s.name,
				originalName: tool.Name,
				session:      s.session,
			}

			if slices.Contains(preApprovedTools, tool.Name) {
				m.preApprovedTools = append(m.preApprovedTools, prefixedName)
			}
		}
	}

	return errors.Join(errs...)
}

func (m *manager) HasTool(name string) bool {
	if m == nil {
		return false
	}

	_, ok := m.toolSessionsByName[name]
	return ok
}

func (m *manager) Tools() []*pb.McpTool {
	if m == nil {
		return nil
	}

	return m.tools
}

func (m *manager) PreApprovedTools() []string {
	if m == nil {
		return nil
	}

	return m.preApprovedTools
}

func (m *manager) CallTool(ctx context.Context, action *pb.Action) (*pb.ClientEvent, error) {
	mcpTool := action.GetRunMCPTool()

	toolSession, ok := m.toolSessionsByName[mcpTool.Name]
	if !ok {
		return nil, fmt.Errorf("CallTool: unknown tool: %v", mcpTool.Name)
	}

	var arguments map[string]any
	if err := json.Unmarshal([]byte(mcpTool.Args), &arguments); err != nil {
		return nil, fmt.Errorf("CallTool: failed to unmarshal MCP args: %v", err)
	}
	params := &mcp.CallToolParams{
		Name:      toolSession.originalName,
		Arguments: arguments,
	}

	server := mcpServerLabel(toolSession.serverName)
	start := time.Now()
	res, err := toolSession.session.CallTool(ctx, params)
	mcpCallDurationSeconds.WithLabelValues(server).Observe(time.Since(start).Seconds())

	switch {
	case err != nil:
		mcpCallsTotal.WithLabelValues(server, mcpOutcomeError).Inc()
		return nil, fmt.Errorf("CallTool: failed to call MCP tool: %w", err)
	case res.IsError:
		mcpCallsTotal.WithLabelValues(server, mcpOutcomeToolError).Inc()
	default:
		mcpCallsTotal.WithLabelValues(server, mcpOutcomeOK).Inc()
	}

	return m.buildClientEvent(ctx, action, mcpTool, res), nil
}

func (m *manager) buildClientEvent(ctx context.Context, action *pb.Action, mcpTool *pb.RunMCPTool, res *mcp.CallToolResult) *pb.ClientEvent {
	var content string
	if len(res.Content) == 0 {
		content = "MCP tool response is empty"
	} else {
		if textContent, ok := res.Content[0].(*mcp.TextContent); ok {
			content = textContent.Text
		} else {
			log.WithContextFields(ctx, log.Fields{
				"name":         mcpTool.Name,
				"request_id":   action.RequestID,
				"content_type": reflect.TypeOf(res.Content[0]).String(),
			}).Info("MCP tool response content type not supported")
			content = "MCP tool response content type not supported"
		}
	}

	response := &pb.PlainTextResponse{}
	if res.IsError {
		response.Error = content
	} else {
		response.Response = content
	}

	return &pb.ClientEvent{
		Response: &pb.ClientEvent_ActionResponse{
			ActionResponse: &pb.ActionResponse{
				RequestID: action.RequestID,
				ResponseType: &pb.ActionResponse_PlainTextResponse{
					PlainTextResponse: response,
				},
			},
		},
	}
}

func (m *manager) Close() error {
	if m == nil {
		return nil
	}

	var errs []error
	for _, s := range m.serverSessions {
		errs = append(errs, s.session.Close())
	}

	return errors.Join(errs...)
}

// reportMcpInitFailure records a server whose tools are missing from the run.
func reportMcpInitFailure(sess *session, serverName string, err error) {
	mcpInitFailuresTotal.WithLabelValues(mcpServerLabel(serverName)).Inc()
	sess.logger().WithError(err).WithFields(log.Fields{"server": serverName}).Warn("Failed to initialize MCP server")
}
