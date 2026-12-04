# Technical Solution Blueprint: Declarative Bypass & Feature Flags (#2)

## 1. Architectural Overview

- **Functional Spec Reference**: [`docs/specs/declarative-bypass-and-feature-flags.md`](../specs/declarative-bypass-and-feature-flags.md)
- **Architect**: Salesforce Technical Architect Subagent (`sfdc-architect`)
- **Target API Version**: `67.0`
- **Recommended Pattern**: Zero-SOQL Custom Metadata Types (`getAll()` / `getInstance()`) + `FeatureManagement.checkPermission()` + Static `@TestVisible` Override Hooks (`BypassManager` & `FeatureFlag`) integrated into `TriggerHandler.validateRun()`

### 1.1 Declarative vs. Programmatic Justification

| Requirement Area             | Chosen Approach (Declarative / Code)                                        | Architectural Rationale                                                                                                                                                                                                          |
| :--------------------------- | :-------------------------------------------------------------------------- | :------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Configuration Storage        | Custom Metadata Types (`Trigger_Bypass__mdt`, `Feature_Flag__mdt`)          | Deployable across sandboxes/production, editable by Admins in Setup without code deployments, and cached in Apex application memory via `getAll()` / `getInstance()` (**0 SOQL queries** in API v51.0+ / v67.0).                 |
| User / Persona Scoping       | Custom Permissions (`FeatureManagement.checkPermission`)                    | Standard Salesforce mechanism to grant bypasses (e.g., integration/migration users) or pilot feature flags to specific Profiles/Permission Sets without hardcoding User IDs or Profile names.                                    |
| Runtime Evaluation & Caching | Apex Services (`BypassManager.cls`, `FeatureFlag.cls`, `inherited sharing`) | Centralizes evaluation order, handles missing/inactive metadata safely (fail-closed for flags, fail-open for triggers), and provides `@TestVisible` in-memory overrides so unit tests never depend on org-specific CMDT records. |
| Trigger Integration          | `TriggerHandler.validateRun()` extension                                    | Preserves 100% backward compatibility with `TriggerHandler.bypass(...)` while adding declarative `BypassManager.isBypassed(handlerName)` enforcement for every subclass.                                                         |

---

## 2. Proposed Metadata & Component Manifest (`force-app/main/default/`)

| Component Type       | API Name              | Target Path                                                       | Action (Create / Modify) | Technical Specification                                                                                                                                                                                                            |
| :------------------- | :-------------------- | :---------------------------------------------------------------- | :----------------------- | :--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Custom Metadata Type | `Trigger_Bypass__mdt` | `objects/Trigger_Bypass__mdt/Trigger_Bypass__mdt.object-meta.xml` | Create                   | Visibility: `Public`. Fields: `Handler_Name__c` (Text 255), `Is_Active__c` (Checkbox, default `false`), `Bypass_All__c` (Checkbox, default `false`), `Custom_Permission__c` (Text 255), `Description__c` (TextArea 255).           |
| Custom Metadata Type | `Feature_Flag__mdt`   | `objects/Feature_Flag__mdt/Feature_Flag__mdt.object-meta.xml`     | Create                   | Visibility: `Public`. Fields: `Is_Active__c` (Checkbox, default `false`), `Custom_Permission__c` (Text 255), `Description__c` (TextArea 255).                                                                                      |
| Apex Class           | `BypassManager`       | `classes/BypassManager.cls` (+ `-meta.xml`)                       | Create                   | `public inherited sharing class BypassManager`. Evaluates programmatic bypasses, `Bypass_All__c` / `'All'` global bypasses, handler-specific `Trigger_Bypass__mdt`, and optional `Custom_Permission__c`.                           |
| Apex Class           | `FeatureFlag`         | `classes/FeatureFlag.cls` (+ `-meta.xml`)                         | Create                   | `public inherited sharing class FeatureFlag`. Evaluates `@TestVisible` overrides, `Feature_Flag__mdt.getInstance(flagName)`, `Is_Active__c`, and optional `Custom_Permission__c`. Exposes `isEnabled(String)` and `getAllFlags()`. |
| Apex Class           | `TriggerHandler`      | `classes/TriggerHandler.cls`                                      | Modify                   | Update `validateRun()` to check `isBypassed(handlerName)                                                                                                                                                                           |     | BypassManager.isBypassed(handlerName)`. |
| Apex Test Class      | `BypassManagerTest`   | `classes/BypassManagerTest.cls` (+ `-meta.xml`)                   | Create                   | Tests programmatic bypasses, `bypassAll()`, handler-specific & global CMDT records, permission-scoped bypasses, unknown/inactive records, and 200+ bulk loop 0-SOQL caching.                                                       |
| Apex Test Class      | `FeatureFlagTest`     | `classes/FeatureFlagTest.cls` (+ `-meta.xml`)                     | Create                   | Tests `setFlag` overrides, active/inactive CMDT flags, permission-scoped flags, unknown/blank flag names, `getAllFlags()`, and 200+ bulk loop 0-SOQL caching.                                                                      |
| Apex Test Class      | `TriggerHandlerTest`  | `classes/TriggerHandlerTest.cls`                                  | Modify                   | Add test methods verifying `TriggerHandler.run()` skips execution when `BypassManager` has an active programmatic or declarative bypass, and resumes when cleared.                                                                 |
| Manifest             | `package.xml`         | `manifest/package.xml`                                            | Modify                   | Add `BypassManager`, `BypassManagerTest`, `FeatureFlag`, `FeatureFlagTest` under `ApexClass`; add `Trigger_Bypass__mdt`, `Feature_Flag__mdt` under `CustomObject`.                                                                 |
| Documentation        | `README.md`           | `README.md`                                                       | Modify                   | Document `BypassManager` and `FeatureFlag` in TOC, Overview, Core Components (with code examples), Project Structure, and CLI Test command.                                                                                        |

---

## 3. Detailed Component Design

### 3.1 Custom Metadata Types

1. **`Trigger_Bypass__mdt`** (`objects/Trigger_Bypass__mdt/`):
    - `Handler_Name__c` (`Text`, length `255`, optional): Exact Apex handler class name (e.g., `AccountTriggerHandler`). Matched case-insensitively (`equalsIgnoreCase`).
    - `Is_Active__c` (`Checkbox`, default `false`): Master toggle for this bypass rule.
    - `Bypass_All__c` (`Checkbox`, default `false`): When `true` (or when `DeveloperName == 'All'`), applies the bypass to all trigger handlers.
    - `Custom_Permission__c` (`Text`, length `255`, optional): API name of a Custom Permission. If blank, the bypass applies org-wide; if populated, the bypass applies only when `FeatureManagement.checkPermission(...)` returns `true` for the running user.
    - `Description__c` (`TextArea`, length `255`, optional): Admin notes explaining why/when the bypass is used.

2. **`Feature_Flag__mdt`** (`objects/Feature_Flag__mdt/`):
    - Uses standard `DeveloperName` as the canonical flag key (e.g., `New_Lead_Routing`).
    - `Is_Active__c` (`Checkbox`, default `false`): Master toggle for the feature flag.
    - `Custom_Permission__c` (`Text`, length `255`, optional): API name of a Custom Permission. If blank, enabled org-wide when active; if populated, enabled only for users holding the permission.
    - `Description__c` (`TextArea`, length `255`, optional): Admin documentation of the feature flag.

### 3.2 `BypassManager.cls` (`inherited sharing`)

- **Public Runtime API**:
    - `public static Boolean isBypassed(String handlerName)`:
        1. Return `false` if `String.isBlank(handlerName)`.
        2. Check programmatic overrides: return `true` if `bypassAllActive == true` or `bypassedHandlers.contains(handlerName)`.
        3. Load declarative records: use `@TestVisible private static List<Trigger_Bypass__mdt> testBypassRecords` if non-null, otherwise `Trigger_Bypass__mdt.getAll().values()` (**0 SOQL queries**).
        4. Iterate records where `record.Is_Active__c == true`:
            - Match if `record.Bypass_All__c == true` OR `'All'.equalsIgnoreCase(record.DeveloperName)` OR `handlerName.equalsIgnoreCase(record.Handler_Name__c)`.
            - If matched:
                - If `String.isBlank(record.Custom_Permission__c)` -> return `true`.
                - Else if `hasPermission(record.Custom_Permission__c)` -> return `true`.
        5. Return `false`.
- **Programmatic Override API**:
    - `public static void bypass(String handlerName)`
    - `public static void clearBypass(String handlerName)`
    - `public static void bypassAll()`
    - `public static void clearBypassAll()`
    - `public static void clearAllBypasses()`
- **Test Isolation Hooks (`@TestVisible`)**:
    - `@TestVisible private static void setTestBypassRecords(List<Trigger_Bypass__mdt> records)`
    - `@TestVisible private static void setTestPermission(String permissionName, Boolean isGranted)`
    - `@TestVisible private static void clearTestOverrides()`
    - `hasPermission(String permissionName)`: checks `testPermissionOverrides` first; otherwise calls `FeatureManagement.checkPermission(permissionName)` inside a `try/catch (Exception e)` returning `false` if an invalid/undeployed permission name is configured.

### 3.3 `FeatureFlag.cls` (`inherited sharing`)

- **Public Runtime API**:
    - `public static Boolean isEnabled(String flagName)`:
        1. Return `false` if `String.isBlank(flagName)`.
        2. Check `@TestVisible private static Map<String, Boolean> flagOverrides`: if `flagOverrides.containsKey(flagName)` -> return `flagOverrides.get(flagName)`.
        3. Resolve `Feature_Flag__mdt` record: if `testFlagRecords != null` lookup by `DeveloperName` in `testFlagRecords`; otherwise call `Feature_Flag__mdt.getInstance(flagName)` (**0 SOQL queries**).
        4. If `record == null || record.Is_Active__c != true` -> return `false`.
        5. If `String.isNotBlank(record.Custom_Permission__c)` -> return `hasPermission(record.Custom_Permission__c)`.
        6. Return `true`.
    - `public static Map<String, Boolean> getAllFlags()`:
        - Evaluates all `Feature_Flag__mdt.getAll().keySet()` (or `testFlagRecords` in tests) plus any keys in `flagOverrides`, returning `Map<String, Boolean>` of `flagName -> isEnabled(flagName)`.
- **Test Isolation Hooks (`@TestVisible`)**:
    - `@TestVisible private static void setFlag(String flagName, Boolean isEnabled)`
    - `@TestVisible private static void setTestFlagRecords(List<Feature_Flag__mdt> records)`
    - `@TestVisible private static void setTestPermission(String permissionName, Boolean isGranted)`
    - `@TestVisible private static void clearOverrides()`

### 3.4 `TriggerHandler.cls` Integration

Update `TriggerHandler.validateRun()` (lines 261–270) to preserve 100% backward compatibility with `TriggerHandler.bypass(...)` while honoring `BypassManager`:

```apex
@TestVisible
protected virtual Boolean validateRun() {
    if (!this.isTriggerExecuting || this.context == null) {
        return false;
    }
    String handlerName = getHandlerName();
    if (isBypassed(handlerName) || BypassManager.isBypassed(handlerName)) {
        return false;
    }
    return true;
}
```

_Note_: `TriggerHandler` continues to own `TriggerHandler.bypassedHandlers` and `TriggerHandler.isBypassed(String)` so existing callers and `TriggerHandlerTest` remain completely unaffected.

---

## 4. Security, Sharing & Governor Limits Guardrails

- **Sharing Model**: Both `BypassManager` and `FeatureFlag` use `public inherited sharing` to align with `TriggerHandler` and run safely in any caller context.
- **SOQL & Governor Limits**: `Trigger_Bypass__mdt.getAll()` and `Feature_Flag__mdt.getInstance()` / `getAll()` read from Salesforce's Apex Metadata Cache and consume **0 SOQL queries** regardless of how many times they are invoked in a 200+ record trigger loop.
- **Fail-Safe Defaults**:
    - `FeatureFlag.isEnabled(...)` fails **closed** (`false`) when a flag is missing, blank, inactive, or lacks the required Custom Permission.
    - `BypassManager.isBypassed(...)` fails **closed** (`false`, i.e., triggers run normally) when no matching active bypass exists or a configured Custom Permission is missing/unassigned.

---

## 5. Test Plan & Acceptance Criteria Mapping

| Test Class           | Test Scenarios                                                                                                                                                                                                                                                                                                                                                                    | AC Covered       |
| :------------------- | :-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | :--------------- |
| `BypassManagerTest`  | Blank/null handler name returns `false`; programmatic `bypass`/`clearBypass`/`bypassAll`/`clearAllBypasses`; active handler-specific CMDT bypass (case-insensitive); inactive CMDT ignored; global `Bypass_All__c` and `DeveloperName = 'All'`; permission-scoped bypass (granted vs. denied vs. invalid permission name); 250-iteration loop consumes `0` `Limits.getQueries()`. | AC-1, AC-4, AC-5 |
| `FeatureFlagTest`    | Blank/null/unknown flag returns `false`; `setFlag` override (`true`/`false`) and `clearOverrides`; active/inactive `Feature_Flag__mdt` via `setTestFlagRecords`; permission-scoped flag (granted vs. denied); `getAllFlags()` merges CMDT + overrides; 250-iteration loop consumes `0` `Limits.getQueries()`.                                                                     | AC-3, AC-4, AC-5 |
| `TriggerHandlerTest` | `TriggerHandler.run()` skips dispatch when `BypassManager.bypass('TestHandler')` or `BypassManager.setTestBypassRecords(...)` is active, and executes normally after `BypassManager.clearAllBypasses()` / `clearTestOverrides()`.                                                                                                                                                 | AC-1, AC-2, AC-5 |

---

## 6. Implementation Guidelines for `sfdc-dev`

1. Follow `.agents/skills/sfdc-dev-workflow/SKILL.md` and target API version `67.0`.
2. Create `Trigger_Bypass__mdt` and `Feature_Flag__mdt` custom metadata types + fields under `force-app/main/default/objects/`.
3. Implement `BypassManager.cls`, `FeatureFlag.cls`, their test classes (`BypassManagerTest.cls`, `FeatureFlagTest.cls`), and update `TriggerHandler.cls` + `TriggerHandlerTest.cls`.
4. Update `manifest/package.xml` and `README.md`.
5. Run Prettier/lint and Apex tests (`TriggerHandlerTest`, `BypassManagerTest`, `FeatureFlagTest`) if an org is connected, and author the post-implementation Detailed Design Document at `docs/design/declarative-bypass-and-feature-flags-detailed-design.md`.
