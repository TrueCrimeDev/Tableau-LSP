// @ts-check

import tseslint from "typescript-eslint";
import prettierConfig from "eslint-config-prettier";

export default tseslint.config(
    tseslint.configs.stylisticTypeChecked,
    tseslint.configs.strictTypeChecked,
    prettierConfig,
    {
        rules: {
            "@typescript-eslint/naming-convention": "error",
            "@typescript-eslint/switch-exhaustiveness-check": ["error", { considerDefaultExhaustiveForUnions: true }],
            eqeqeq: "error",
            "no-throw-literal": "off",
            "@typescript-eslint/only-throw-error": "error",
            "no-shadow": "off",
            "@typescript-eslint/no-shadow": "error",
            "no-duplicate-imports": "error",
            "sort-imports": ["error", { allowSeparatedGroups: true }],
        },
        languageOptions: {
            parserOptions: {
                projectService: true,
                tsconfigRootDir: import.meta.dirname,
            },
        },
    },
    {
        // Generated and downloaded trees are not source.
        ignores: [
            "**/*.js",
            "**/*.mjs",
            "out/**",
            "coverage/**",
            "test-results/**",
            "release-artifacts/**",
            ".vscode-test/**",
            ".vscode-dev/**",
            ".archive/**",
            ".history/**",
            ".worktrees/**",
            // Linting src/tests stalls for minutes; the cause is not identified.
            // tsconfig.json excludes test files, so they are left out here as well.
            "src/tests/**",
            "**/*.test.ts",
        ],
    },
);
