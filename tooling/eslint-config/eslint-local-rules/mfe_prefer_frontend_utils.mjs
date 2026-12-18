export const FRONTEND_UTILS_SOURCE = '@gitlab/frontend-utils';

export const MESSAGES = {
  preferFrontendUtils: 'Import `{{ name }}` from `{{ source }}`.',
};

// The version the name map and the exclusions below were checked against. Re-check them before bumping it.
export const AUDITED_PACKAGE_VERSION = '0.6.2';

/**
 * Monolith utility modules mapped to the names `@gitlab/frontend-utils` exports
 * with the same behaviour. A name both export goes in `EXCLUDED_NAMES_BY_MODULE`
 * instead when the package version behaves differently.
 */
export const PACKAGE_NAMES_BY_MODULE = {
  '~/lib/utils/common_utils': new Set([
    'convertObjectProps',
    'convertObjectPropsToCamelCase',
    'convertObjectPropsToSnakeCase',
    'getCookie',
    'roundToNearestHalf',
    'setCookie',
  ]),
  '~/lib/utils/http_status': new Set([
    'HTTP_STATUS_ABORTED',
    'HTTP_STATUS_ACCEPTED',
    'HTTP_STATUS_ALREADY_REPORTED',
    'HTTP_STATUS_BAD_REQUEST',
    'HTTP_STATUS_CONFLICT',
    'HTTP_STATUS_CREATED',
    'HTTP_STATUS_FORBIDDEN',
    'HTTP_STATUS_GONE',
    'HTTP_STATUS_IM_A_TEAPOT',
    'HTTP_STATUS_IM_USED',
    'HTTP_STATUS_INTERNAL_SERVER_ERROR',
    'HTTP_STATUS_METHOD_NOT_ALLOWED',
    'HTTP_STATUS_MULTI_STATUS',
    'HTTP_STATUS_NON_AUTHORITATIVE_INFORMATION',
    'HTTP_STATUS_NOT_FOUND',
    'HTTP_STATUS_NO_CONTENT',
    'HTTP_STATUS_OK',
    'HTTP_STATUS_PARTIAL_CONTENT',
    'HTTP_STATUS_PAYLOAD_TOO_LARGE',
    'HTTP_STATUS_REQUEST_TIMEOUT',
    'HTTP_STATUS_RESET_CONTENT',
    'HTTP_STATUS_SERVICE_UNAVAILABLE',
    'HTTP_STATUS_TOO_MANY_REQUESTS',
    'HTTP_STATUS_UNAUTHORIZED',
    'HTTP_STATUS_UNPROCESSABLE_ENTITY',
    'successCodes',
  ]),
  '~/lib/utils/local_storage': new Set([
    'getSessionStorageValue',
    'getStorageValue',
    'removeSessionStorageValue',
    'removeStorageValue',
    'saveSessionStorageValue',
    'saveStorageValue',
  ]),
  '~/lib/utils/number_utils': new Set([
    'bytesToGiB',
    'bytesToKiB',
    'bytesToMiB',
    'changeInPercent',
    'formattedChangeInPercent',
    'isNumeric',
    'isPositiveInteger',
    'median',
    'splitDecimalNumber',
  ]),
  '~/lib/utils/text_utility': new Set([
    'COLON',
    'HYPHEN',
    'NEWLINE',
    'addDelimiter',
    'capitalizeFirstCharacter',
    'convertEachWordToTitleCase',
    'convertToCamelCase',
    'convertToSentenceCase',
    'convertToSnakeCase',
    'convertToTitleCase',
    'convertUnicodeToAscii',
    'dasherize',
    'escapeShellString',
    'findInvalidBranchNameCharacters',
    'highCountTrim',
    'humanize',
    'limitedCounterWithDelimiter',
    'markdownConfig',
    'slugify',
    'slugifyWithUnderscore',
    'splitCamelCase',
    'strictMarkdownConfig',
    'stripHtml',
    'stripQuotes',
    'truncate',
    'truncateSha',
  ]),
  '~/lib/utils/url_utility': new Set([
    'DASH_SCOPE',
    'PATH_SEPARATOR',
    'buildURLwithRefType',
    'cleanEndingSeparator',
    'cleanLeadingSeparator',
    'doesHashExistInUrl',
    'encodeSaferUrl',
    'encodeUrlHash',
    'escapeFileUrl',
    'getBaseURL',
    'getLocationHash',
    'getNormalizedURL',
    'getUrlParamsArray',
    'isAbsolute',
    'isAbsoluteOrRootRelative',
    'isExternal',
    'isHostLike',
    'isRootRelative',
    'isSameOriginUrl',
    'isValidURL',
    'joinPaths',
    'mergeUrlParams',
    'objectToQuery',
    'pathSegments',
    'queryToObject',
    'refreshCurrentPage',
    'relativePathToAbsolute',
    'removeLastSlashInUrlPath',
    'removeUrlProtocol',
    'safeDecodeURIComponent',
    'setLocationHash',
    'setUrlFragment',
    'stripPathTail',
    'updateHistory',
    'urlParamsToArray',
    'visitUrl',
  ]),
};

const URL_FALLBACK =
  'does not fall back to `window.location` or `gon.relative_url_root` without explicit arguments';

// Names both export whose package version behaves differently, with the difference.
export const EXCLUDED_NAMES_BY_MODULE = {
  '~/lib/utils/number_utils': {
    countFloatingPointDigits: 'returns 4 instead of 0 for integers',
    numberToHumanSize: 'does not translate units unless the caller passes `gettext`',
    numberToHumanSizeSplit: 'does not translate units unless the caller passes `gettext`',
    numberToMetricPrefix: 'returns `1000k` instead of `1m` near a million',
  },
  '~/lib/utils/text_utility': {
    truncateByWords: 'adds an ellipsis to short text that contains repeated whitespace',
  },
  '~/lib/utils/url_utility': {
    appendLineRangeHashToUrl: URL_FALLBACK,
    constructWebIDEPath: URL_FALLBACK,
    getHTTPProtocol: URL_FALLBACK,
    getLineRangeFromHash: URL_FALLBACK,
    getParameterByName: URL_FALLBACK,
    getParameterValues: URL_FALLBACK,
    isReasonableGitUrl: 'throws instead of returning `false` for URLs like `http://256.1.1.1`',
    parseUrlPathname: URL_FALLBACK,
    removeParams: URL_FALLBACK,
    setUrlParams: URL_FALLBACK,
    stripRelativeUrlRootFromPath: URL_FALLBACK,
    webIDEUrl: URL_FALLBACK,
  },
};

// Package modules with no `~/lib/utils` counterpart to cover, with the reason.
export const EXCLUDED_MODULES = {
  locale:
    '`~/locale` and the package each build their own Jed instance and delete `window.translations`, so mixing them drops translations',
};

const packageNamesFor = (source) =>
  PACKAGE_NAMES_BY_MODULE[source.replace(/\.js$/, '')] ?? new Set();

const exportedName = (node) => (node.type === 'Identifier' ? node.name : node.value);

export const mfePreferFrontendUtils = {
  meta: {
    type: 'suggestion',
    docs: {
      description: 'require utilities that @gitlab/frontend-utils exports to be imported from it',
    },
    messages: MESSAGES,
    schema: [],
  },
  create(context) {
    const reportCovered = (source, names) => {
      const covered = packageNamesFor(source);

      names.forEach(({ node, name }) => {
        if (covered.has(name)) {
          context.report({
            node,
            messageId: 'preferFrontendUtils',
            data: { name, source: FRONTEND_UTILS_SOURCE },
          });
        }
      });
    };

    return {
      ImportDeclaration(node) {
        reportCovered(
          node.source.value,
          node.specifiers
            .filter((specifier) => specifier.type === 'ImportSpecifier')
            .map((specifier) => ({ node: specifier, name: exportedName(specifier.imported) })),
        );
      },
      ExportNamedDeclaration(node) {
        if (!node.source) return;

        reportCovered(
          node.source.value,
          node.specifiers.map((specifier) => ({
            node: specifier,
            name: exportedName(specifier.local),
          })),
        );
      },
    };
  },
};
