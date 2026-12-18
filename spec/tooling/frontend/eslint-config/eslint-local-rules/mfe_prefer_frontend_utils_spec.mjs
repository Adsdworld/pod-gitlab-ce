import { readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { Linter, RuleTester } from 'eslint';
import vueEslintParser from 'vue-eslint-parser';
import { describe, expect, it } from 'vitest';
import * as frontendUtils from '@gitlab/frontend-utils';
import {
  AUDITED_PACKAGE_VERSION,
  EXCLUDED_MODULES,
  EXCLUDED_NAMES_BY_MODULE,
  FRONTEND_UTILS_SOURCE,
  PACKAGE_NAMES_BY_MODULE,
  mfePreferFrontendUtils,
} from '../../../../../tooling/eslint-config/eslint-local-rules/mfe_prefer_frontend_utils';

const ROOT = path.resolve(import.meta.dirname, '../../../../..');
const MONOLITH_UTILS_DIR = path.join(ROOT, 'app/assets/javascripts/lib/utils');
const PACKAGE_DIST_DIR = path.join(ROOT, 'node_modules/@gitlab/frontend-utils/dist');

const monolithModule = (packageModule) => `~/lib/utils/${packageModule}`;
const packageModuleOf = (module) => module.replace('~/lib/utils/', '');

// Hashed build chunks (`sprintf-BUqFANYT.js`) and the `index` barrel are not subpaths.
const PACKAGE_MODULES = readdirSync(PACKAGE_DIST_DIR)
  .filter((file) => /^[a-z_]+\.js$/.test(file) && file !== 'index.js')
  .map((file) => file.replace(/\.js$/, ''));

// Parsed rather than imported: the monolith files use `~` aliases and browser globals.
const exportNames = (file) => {
  const { ast } = vueEslintParser.parseForESLint(readFileSync(file, 'utf8'), {
    ecmaVersion: 'latest',
    sourceType: 'module',
  });

  return ast.body.flatMap((node) => {
    if (node.type === 'ExportAllDeclaration') {
      throw new Error(`${file} uses \`export *\`; list its names by hand.`);
    }
    if (node.type !== 'ExportNamedDeclaration') return [];
    if (node.declaration?.declarations) return node.declaration.declarations.map((d) => d.id.name);
    if (node.declaration?.id) return [node.declaration.id.name];

    return node.specifiers.map((specifier) => specifier.exported.name);
  });
};

const sharedNames = (module) => {
  const packageModule = packageModuleOf(module);
  const monolithNames = new Set(exportNames(path.join(MONOLITH_UTILS_DIR, `${packageModule}.js`)));

  return exportNames(path.join(PACKAGE_DIST_DIR, `${packageModule}.js`)).filter((name) =>
    monolithNames.has(name),
  );
};

const error = (name) => ({
  messageId: 'preferFrontendUtils',
  data: { name, source: FRONTEND_UTILS_SOURCE },
});

const ruleTester = new RuleTester({
  languageOptions: {
    parser: vueEslintParser,
    ecmaVersion: 2022,
    sourceType: 'module',
  },
});

ruleTester.run('mfe-prefer-frontend-utils', mfePreferFrontendUtils, {
  valid: [
    {
      name: 'ignores a name the package does not export',
      filename: 'test.js',
      code: "import { roundOffFloat } from '~/lib/utils/common_utils';",
    },
    {
      name: 'ignores a name whose package version behaves differently',
      filename: 'test.js',
      code: "import { truncateByWords } from '~/lib/utils/text_utility';",
    },
    {
      name: 'ignores ~/locale, because two Jed instances on one page break translations',
      filename: 'test.js',
      code: "import { __, s__, sprintf } from '~/locale';",
    },
    {
      name: 'ignores a namespace import, whose used names it cannot tell',
      filename: 'test.js',
      code: "import * as urlUtility from '~/lib/utils/url_utility';",
    },
    {
      filename: 'test.js',
      code: "import urlUtility from '~/lib/utils/url_utility';",
    },
    {
      filename: 'test.js',
      code: "export * from '~/lib/utils/url_utility';",
    },
    {
      filename: 'test.js',
      code: "import { joinPaths, visitUrl } from '@gitlab/frontend-utils';",
    },
    {
      name: 'ignores modules other than the monolith utility modules',
      filename: 'test.js',
      code: "import { joinPaths } from 'ee/security_orchestration/utils';",
    },
    {
      filename: 'test.js',
      code: "export { roundOffFloat } from '~/lib/utils/common_utils';",
    },
    {
      name: 'ignores a local export, which is not a re-export',
      filename: 'test.js',
      code: 'const joinPaths = () => {};\nexport { joinPaths };',
    },
  ],
  invalid: [
    {
      filename: 'test.js',
      code: "import { joinPaths } from '~/lib/utils/url_utility';",
      errors: [error('joinPaths')],
    },
    {
      filename: 'test.js',
      code: "import { joinPaths } from '~/lib/utils/url_utility.js';",
      errors: [error('joinPaths')],
    },
    {
      filename: 'test.js',
      code: "import { convertObjectPropsToCamelCase } from '~/lib/utils/common_utils';",
      errors: [error('convertObjectPropsToCamelCase')],
    },
    {
      filename: 'test.js',
      code: "import { capitalizeFirstCharacter } from '~/lib/utils/text_utility';",
      errors: [error('capitalizeFirstCharacter')],
    },
    {
      filename: 'test.js',
      code: "import { getStorageValue } from '~/lib/utils/local_storage';",
      errors: [error('getStorageValue')],
    },
    {
      filename: 'test.js',
      code: "import { truncate } from '~/lib/utils/text_utility';",
      errors: [error('truncate')],
    },
    {
      filename: 'test.js',
      code: "import { isPositiveInteger } from '~/lib/utils/number_utils';",
      errors: [error('isPositiveInteger')],
    },
    {
      filename: 'test.js',
      code: "import { HTTP_STATUS_OK } from '~/lib/utils/http_status';",
      errors: [error('HTTP_STATUS_OK')],
    },
    {
      name: 'reports each covered specifier and leaves the others alone',
      filename: 'test.js',
      code: "import { roundOffFloat, setUrlFragment, visitUrl } from '~/lib/utils/url_utility';",
      errors: [error('setUrlFragment'), error('visitUrl')],
    },
    {
      name: 'reports the imported name of an aliased import',
      filename: 'test.js',
      code: "import { joinPaths as join } from '~/lib/utils/url_utility';",
      errors: [error('joinPaths')],
    },
    {
      filename: 'test.js',
      code: "import urlUtility, { visitUrl } from '~/lib/utils/url_utility';",
      errors: [error('visitUrl')],
    },
    {
      filename: 'test.js',
      code: "export { joinPaths } from '~/lib/utils/url_utility';",
      errors: [error('joinPaths')],
    },
    {
      filename: 'test.js',
      code: "export { joinPaths as join } from '~/lib/utils/url_utility.js';",
      errors: [error('joinPaths')],
    },
    {
      filename: 'test.vue',
      code: `
<script>
import { visitUrl } from '~/lib/utils/url_utility';

export default {
  methods: {
    open(url) {
      visitUrl(url);
    },
  },
};
</script>
      `,
      errors: [error('visitUrl')],
    },
  ],
});

describe('mfe-prefer-frontend-utils message', () => {
  it('names the imported utility and the package to import it from', () => {
    const linter = new Linter({ configType: 'flat' });
    const [message] = linter.verify(
      "import { joinPaths } from '~/lib/utils/url_utility';",
      [
        {
          plugins: { local: { rules: { 'mfe-prefer-frontend-utils': mfePreferFrontendUtils } } },
          rules: { 'local/mfe-prefer-frontend-utils': 'error' },
        },
      ],
      'test.js',
    );

    expect(message.message).toContain('joinPaths');
    expect(message.message).toContain('@gitlab/frontend-utils');
  });
});

const listedNames = () =>
  Object.values(PACKAGE_NAMES_BY_MODULE).flatMap((moduleNames) => [...moduleNames]);

describe('PACKAGE_NAMES_BY_MODULE', () => {
  it('maps every package module, or excludes it with a reason', () => {
    const unmapped = PACKAGE_MODULES.filter(
      (packageModule) =>
        !(monolithModule(packageModule) in PACKAGE_NAMES_BY_MODULE) &&
        !EXCLUDED_MODULES[packageModule],
    );

    expect(PACKAGE_MODULES.length).toBeGreaterThan(0);
    expect(unmapped).toEqual([]);
  });

  it.each(Object.keys(PACKAGE_NAMES_BY_MODULE))(
    'lists or excludes every name %s shares with the package',
    (module) => {
      const listed = PACKAGE_NAMES_BY_MODULE[module];
      const excluded = EXCLUDED_NAMES_BY_MODULE[module] ?? {};
      const undecided = sharedNames(module).filter(
        (name) => !listed.has(name) && !(name in excluded),
      );

      expect(undecided).toEqual([]);
    },
  );

  it('never both lists and excludes a name, and gives every exclusion a reason', () => {
    Object.entries(EXCLUDED_NAMES_BY_MODULE).forEach(([module, excluded]) => {
      Object.entries(excluded).forEach(([name, reason]) => {
        expect(PACKAGE_NAMES_BY_MODULE[module]?.has(name), `${module} ${name}`).not.toBe(true);
        expect(reason, `${module} ${name}`).not.toBe('');
      });
    });
    Object.values(EXCLUDED_MODULES).forEach((reason) => expect(reason).not.toBe(''));
  });

  it('was audited against the installed @gitlab/frontend-utils version', () => {
    const rootPackage = JSON.parse(readFileSync(path.join(ROOT, 'package.json'), 'utf8'));

    // Re-check PACKAGE_NAMES_BY_MODULE and the exclusions before updating AUDITED_PACKAGE_VERSION.
    expect(rootPackage.dependencies['@gitlab/frontend-utils']).toBe(AUDITED_PACKAGE_VERSION);
  });

  it.each(Object.keys(PACKAGE_NAMES_BY_MODULE))('lists at least one name for %s', (module) => {
    expect([...(PACKAGE_NAMES_BY_MODULE[module] ?? [])].length).toBeGreaterThan(0);
  });

  it('lists only names the installed @gitlab/frontend-utils exports', () => {
    const missing = listedNames().filter((name) => !(name in frontendUtils));

    expect(listedNames().length).toBeGreaterThan(0);
    expect(missing).toEqual([]);
  });

  it('leaves out names whose package version behaves differently', () => {
    expect(listedNames()).toContain('capitalizeFirstCharacter');
    expect(listedNames()).not.toContain('truncateByWords');
    expect(listedNames()).not.toContain('setUrlParams');
    expect(listedNames()).not.toContain('removeParams');
    expect(listedNames()).not.toContain('numberToHumanSize');
    expect(listedNames()).not.toContain('numberToHumanSizeSplit');
  });
});
