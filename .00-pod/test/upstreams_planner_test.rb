# frozen_string_literal: true

require_relative '../../lib/gitlab/upstreams/planner'

PARENTS = {
  'a' => nil, 'b' => 'a', 'c' => 'b', 'x' => 'b', 'y' => 'b', 'z' => 'b'
}.freeze

ANCESTOR = ->(from, to) do
  to = PARENTS[to] while to && to != from
  to == from
end

MAIN = 'refs/heads/main'
TOPIC = 'refs/heads/topic'

def run(hub:, upstreams:, last: {})
  state = upstreams.keys.to_h do |id|
    [id, last.to_h { |name, value| [name, value.is_a?(Hash) ? value.fetch(id) : [value, value]] }]
  end
  Gitlab::Upstreams::Planner.new(hub: hub, upstreams: upstreams, state: state, ancestor: ANCESTOR).plan
end

def check(label, result, targets, conflicts = [])
  got = [result.targets.compact, result.conflicts.map { |_, copy, value| [copy, value] }]
  abort "FAILED #{label}: #{got.inspect}" unless got == [targets, conflicts]
  puts "ok #{label}"
end

def m(value) = { MAIN => value }

check 'initial copy into an empty upstream', run(hub: m('a'), upstreams: { 1 => {} }), m('a')
check 'initial copy into an empty hub', run(hub: {}, upstreams: { 1 => m('a') }), m('a')
check 'commit in the hub', run(hub: m('b'), upstreams: { 1 => m('a') }, last: m('a')), m('b')
check 'commit upstream', run(hub: m('a'), upstreams: { 1 => m('b'), 2 => m('a') }, last: m('a')), m('b')
check 'force push upstream', run(hub: m('c'), upstreams: { 1 => m('x') }, last: m('c')), m('x')
check 'rewind in the hub', run(hub: m('a'), upstreams: { 1 => m('b') }, last: m('b')), m('a')
check 'branch creation', run(hub: m('a').merge(TOPIC => 'b'), upstreams: { 1 => m('a') }, last: m('a')),
  m('a').merge(TOPIC => 'b')
check 'branch deletion', run(hub: m('a'), upstreams: { 1 => m('a').merge(TOPIC => 'b') },
  last: m('a').merge(TOPIC => 'b')), m('a')
check 'fast forward on both sides', run(hub: m('b'), upstreams: { 1 => m('c') }, last: m('a')), m('c')
check 'diverged: the hub keeps the name', run(hub: m('x'), upstreams: { 1 => m('y') }, last: m('b')),
  m('x').merge("#{MAIN}-conflict-1" => 'y'), [["#{MAIN}-conflict-1", 'y']]
check 'two upstreams diverge', run(hub: m('b'), upstreams: { 1 => m('x'), 2 => m('y') }, last: m('b')),
  m('x').merge("#{MAIN}-conflict-1" => 'y'), [["#{MAIN}-conflict-1", 'y']]
check 'numbering', run(hub: m('x').merge("#{MAIN}-conflict-1" => 'z'),
  upstreams: { 1 => m('y').merge("#{MAIN}-conflict-1" => 'z') },
  last: m('b').merge("#{MAIN}-conflict-1" => 'z')),
  m('x').merge("#{MAIN}-conflict-1" => 'z', "#{MAIN}-conflict-2" => 'y'), [["#{MAIN}-conflict-2", 'y']]
check 'rewind against a commit', run(hub: m('a'), upstreams: { 1 => m('c') }, last: m('b')),
  m('a').merge("#{MAIN}-conflict-1" => 'c'), [["#{MAIN}-conflict-1", 'c']]
check 'deletion against a commit', run(hub: { TOPIC => 'a' }, upstreams: { 1 => m('c').merge(TOPIC => 'a') },
  last: m('b').merge(TOPIC => 'a')), m('c').merge(TOPIC => 'a')
check 'refused push is not reapplied after a revert', run(hub: m('a'), upstreams: { 1 => m('a'), 2 => m('b') },
  last: { MAIN => { 1 => ['a', 'b'], 2 => ['b', 'b'] } }), m('a')
check 'emptied hub deletes nothing', run(hub: {}, upstreams: { 1 => m('b') }, last: m('b')), m('b')
check 'new upstream with another main does not overwrite the hub',
  Gitlab::Upstreams::Planner.new(hub: m('x'), upstreams: { 1 => m('x'), 2 => m('y') },
    state: { 1 => { MAIN => %w[x x] }, 2 => {} }, ancestor: ANCESTOR).plan,
  m('x').merge("#{MAIN}-conflict-1" => 'y'), [["#{MAIN}-conflict-1", 'y']]
check 'new upstream ahead of the hub fast forwards',
  Gitlab::Upstreams::Planner.new(hub: m('a'), upstreams: { 1 => m('a'), 2 => m('b') },
    state: { 1 => { MAIN => %w[a a] }, 2 => {} }, ancestor: ANCESTOR).plan, m('b')
