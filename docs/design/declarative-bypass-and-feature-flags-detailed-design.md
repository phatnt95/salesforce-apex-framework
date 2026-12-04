# Detailed Design Document: Declarative Bypass & Feature Flags (`BypassManager` + `FeatureFlag`)

## 1. Document Overview & Metadata

| Attribute                         | Details                                                                                                                                    |
| :-------------------------------- | :----------------------------------------------------------------------------------------------------------------------------------------- |
| **Feature Name**                  | Declarative Bypass & Feature Flags (`BypassManager` + `FeatureFlag`)                                                                       |
| **Functional Spec Reference**     | [`docs/specs/declarative-bypass-and-feature-flags.md`](../specs/declarative-bypass-and-feature-flags.md)                                   |
| **Architect Blueprint Reference** | [`docs/architecture/declarative-bypass-and-feature-flags-blueprint.md`](../architecture/declarative-bypass-and-feature-flags-blueprint.md) |
| **Author**                        | Salesforce Developer Subagent (`sfdc-dev`)                                                                                                 |
| **Salesforce API Version**        | `67.0`                                                                                                                                     |
| **Status**                        | `Implemented`                                                                                                                              |

### 1.1 Executive Summary

This feature introduces declarative, zero-SOQL trigger bypasses and feature toggles to the Salesforce Apex Framework via two Custom Metadata Types (`Trigger_Bypass__mdt` and `Feature_Flag__mdt`) and two `inherited sharing` Apex services (`BypassManager` and `FeatureFlag`). System Administrators can toggle triggers or pilot features by Custom Permission in Setup without deploying code, while `TriggerHandler.validateRun()` enforces both legacy programmatic bypasses (`TriggerHandler.bypass(...)`) and `BypassManager.isBypassed(...)` seamlessly.

---

## 2. Solution Architecture & Data Flow

### 2.1 Component Architecture Diagram

```mermaid
sequenceDiagram
    actor Admin as System Administrator
    participant Setup as Salesforce Setup (CMDT & Custom Permissions)
    participant Trigger as Apex Trigger / Business Service
    participant Handler as TriggerHandler.validateRun()
    participant BM as BypassManager
    participant FF as FeatureFlag
    participant Cache as Apex Metadata Cache (getAll / getInstance)

    Admin->>Setup: Configures Trigger_Bypass__mdt / Feature_Flag__mdt
    Trigger->>Handler: new AccountTriggerHandler().run()
    Handler->>Handler: Checks TriggerHandler.isBypassed(handlerName)
    Handler->>BM: BypassManager.isBypassed(handlerName)
    BM->>BM: Checks programmatic bypassAll / bypassedHandlers
    BM->>Cache: Trigger_Bypass__mdt.getAll().values() (0 SOQL, cached)
    BM->>Setup: FeatureManagement.checkPermission() (if Custom_Permission__c set)
    BM-->>Handler: Returns Boolean (true = skip trigger)

    Trigger->>FF: FeatureFlag.isEnabled('New_Lead_Routing')
    FF->>FF: Checks @TestVisible flagOverrides
    FF->>Cache: Feature_Flag__mdt.getInstance(flagName) (0 SOQL)
    FF->>Setup: FeatureManagement.checkPermission() (if Custom_Permission__c set)
    FF-->>Trigger: Returns Boolean (fail-closed false if missing/inactive)
```

---

## 3. Data Model & Schema Design

### 3.1 Custom Metadata Types

| Object API Name       | Type                 | Visibility | Purpose in Solution                                                                                             |
| :-------------------- | :------------------- | :--------- | :-------------------------------------------------------------------------------------------------------------- |
| `Trigger_Bypass__mdt` | Custom Metadata Type | `Public`   | Stores declarative trigger bypass rules per handler or globally, optionally scoped by Custom Permission.        |
| `Feature_Flag__mdt`   | Custom Metadata Type | `Public`   | Stores declarative feature toggle definitions keyed by `DeveloperName`, optionally scoped by Custom Permission. |

### 3.2 Fields Specification

| Object                | Field API Name         | Field Label       | Data Type | Values / Length | Required | Manageability / Notes                                                                       |
| :-------------------- | :--------------------- | :---------------- | :-------- | :-------------- | :------- | :------------------------------------------------------------------------------------------ |
| `Trigger_Bypass__mdt` | `Handler_Name__c`      | Handler Name      | Text      | `255`           | No       | `SubscriberControlled`. Matched case-insensitively (`equalsIgnoreCase`).                    |
| `Trigger_Bypass__mdt` | `Is_Active__c`         | Is Active         | Checkbox  | Default `false` | No       | `SubscriberControlled`. Master toggle for the bypass rule.                                  |
| `Trigger_Bypass__mdt` | `Bypass_All__c`        | Bypass All        | Checkbox  | Default `false` | No       | `SubscriberControlled`. When `true` (or `DeveloperName == 'All'`), applies to all handlers. |
| `Trigger_Bypass__mdt` | `Custom_Permission__c` | Custom Permission | Text      | `255`           | No       | `SubscriberControlled`. Optional Custom Permission API name; blank = org-wide.              |
| `Trigger_Bypass__mdt` | `Description__c`       | Description       | TextArea  | `255`           | No       | `SubscriberControlled`. Admin documentation notes.                                          |
| `Feature_Flag__mdt`   | `Is_Active__c`         | Is Active         | Checkbox  | Default `false` | No       | `SubscriberControlled`. Master toggle for the feature flag.                                 |
| `Feature_Flag__mdt`   | `Custom_Permission__c` | Custom Permission | Text      | `255`           | No       | `SubscriberControlled`. Optional Custom Permission API name; blank = org-wide.              |
| `Feature_Flag__mdt`   | `Description__c`       | Description       | TextArea  | `255`           | No       | `SubscriberControlled`. Admin documentation notes.                                          |

---

## 4. Backend Design (Apex & Automation)

### 4.1 Apex Classes & Methods

| Class Name       | Sharing Declaration                | Method Signature                                       | Purpose                                                                                                                    |
| :--------------- | :--------------------------------- | :----------------------------------------------------- | :------------------------------------------------------------------------------------------------------------------------- |
| `BypassManager`  | `public inherited sharing`         | `public static Boolean isBypassed(String handlerName)` | Evaluates programmatic bypasses and active `Trigger_Bypass__mdt` rules (with optional `Custom_Permission__c`).             |
| `BypassManager`  | `public inherited sharing`         | `public static void bypass(String handlerName)`        | Programmatically bypasses a specific handler for the transaction.                                                          |
| `BypassManager`  | `public inherited sharing`         | `public static void clearBypass(String handlerName)`   | Clears a programmatic handler-specific bypass.                                                                             |
| `BypassManager`  | `public inherited sharing`         | `public static void bypassAll()`                       | Programmatically bypasses all handlers for the transaction.                                                                |
| `BypassManager`  | `public inherited sharing`         | `public static void clearBypassAll()`                  | Clears the programmatic global bypass flag.                                                                                |
| `BypassManager`  | `public inherited sharing`         | `public static void clearAllBypasses()`                | Clears all programmatic handler-specific and global bypasses.                                                              |
| `FeatureFlag`    | `public inherited sharing`         | `public static Boolean isEnabled(String flagName)`     | Evaluates `@TestVisible` overrides, `Feature_Flag__mdt.getInstance(flagName)`, `Is_Active__c`, and `Custom_Permission__c`. |
| `FeatureFlag`    | `public inherited sharing`         | `public static Map<String, Boolean> getAllFlags()`     | Evaluates all configured `Feature_Flag__mdt` records plus active overrides.                                                |
| `TriggerHandler` | `public inherited sharing virtual` | `protected virtual Boolean validateRun()`              | Updated to check `isBypassed(handlerName) \|\| BypassManager.isBypassed(handlerName)`.                                     |

### 4.2 SOQL Queries & Metadata Cache Access

- **Zero SOQL Queries**: Neither `BypassManager` nor `FeatureFlag` executes SOQL queries.
    - `BypassManager.getBypassRecords()` caches `Trigger_Bypass__mdt.getAll().values()` in a transaction-scoped static list (`cachedBypassRecords`).
    - `FeatureFlag.resolveFlagRecord(String)` uses `Feature_Flag__mdt.getInstance(flagName)` and `FeatureFlag.getCachedFlagMap()` caches `Feature_Flag__mdt.getAll()`.

### 4.3 Governor Limits & Bulkification Analysis

| Resource / Limit    | Governor Limit (Synchronous) | Solution Usage | Mitigation Strategy                                                                        |
| :------------------ | :--------------------------- | :------------- | :----------------------------------------------------------------------------------------- |
| **SOQL Queries**    | 100                          | `0`            | Uses Apex Custom Metadata Cache (`getAll()` / `getInstance()`) + static transaction cache. |
| **SOQL Query Rows** | 50,000                       | `0`            | No SOQL queries executed.                                                                  |
| **DML Statements**  | 150                          | `0`            | Read-only evaluation in memory.                                                            |

### 4.4 Error & Exception Handling (Fail-Closed Design)

- `FeatureManagement.checkPermission(permissionName)` is wrapped in a `try/catch (Exception ex)` block in both `BypassManager.hasPermission()` and `FeatureFlag.hasPermission()`. If an admin enters a non-existent or undeployed Custom Permission API name, evaluation safely returns `false` instead of throwing an unhandled runtime exception.
- `FeatureFlag.isEnabled(...)` returns `false` for `null`, blank, missing, or inactive flags.
- `BypassManager.isBypassed(...)` returns `false` for `null`, blank, or unmatched handler names so triggers continue executing normally.

---

## 5. Frontend Design (Lightning Web Components)

Not applicable. This feature is a pure Apex & Custom Metadata framework capability with no LWC UI components.

---

## 6. Security & Access Control Design

- **Class Sharing**: `BypassManager`, `FeatureFlag`, and `TriggerHandler` all use `public inherited sharing` to respect the caller's sharing context.
- **Custom Metadata Visibility**: Both `Trigger_Bypass__mdt` and `Feature_Flag__mdt` are configured with `<visibility>Public</visibility>` so subscriber/org code and admins can inspect and configure records in Setup.
- **Permission Scoping**: Access-scoped bypasses and feature rollouts rely on standard Salesforce Custom Permissions evaluated via `FeatureManagement.checkPermission()`, avoiding hardcoded Profile names or User IDs.

---

## 7. Testing & Quality Assurance Strategy

### 7.1 `BypassManagerTest.cls`

| Test Method                                              | Acceptance Criterion | Verified Behavior                                                                             |
| :------------------------------------------------------- | :------------------- | :-------------------------------------------------------------------------------------------- |
| `testBlankAndNullHandlerNameReturnsFalse`                | AC-1, AC-5           | `null`, empty, and whitespace handler names return `false` even when `bypassAll()` is active. |
| `testProgrammaticBypassAndClear`                         | AC-1, AC-5           | `bypass()`, `clearBypass()`, and null/blank no-ops isolate handlers accurately.               |
| `testProgrammaticBypassAllAndClearAll`                   | AC-1, AC-5           | `bypassAll()`, `clearBypassAll()`, and `clearAllBypasses()` toggle global bypass state.       |
| `testDeclarativeHandlerBypassCaseInsensitive`            | AC-1, AC-5           | Active `Trigger_Bypass__mdt` matches `Handler_Name__c` case-insensitively.                    |
| `testInactiveDeclarativeBypassIgnored`                   | AC-1, AC-5           | `Is_Active__c = false` records are ignored even if `Bypass_All__c = true`.                    |
| `testDeclarativeGlobalBypassViaCheckboxAndDeveloperName` | AC-1, AC-5           | Global bypass triggers via `Bypass_All__c = true` or `DeveloperName = 'All'`.                 |
| `testPermissionScopedBypass`                             | AC-1, AC-5           | Enforces `Custom_Permission__c` (granted, denied, and invalid permission fail-closed).        |
| `testBulkLoopZeroSoqlQueries`                            | AC-4, AC-5           | 250 consecutive `isBypassed()` calls consume `0` SOQL queries.                                |

### 7.2 `FeatureFlagTest.cls`

| Test Method                                 | Acceptance Criterion | Verified Behavior                                                                       |
| :------------------------------------------ | :------------------- | :-------------------------------------------------------------------------------------- |
| `testBlankNullAndUnknownFlagReturnsFalse`   | AC-3, AC-5           | `null`, blank, and unknown flag names fail closed (`false`).                            |
| `testFlagOverridesAndClear`                 | AC-3, AC-5           | `@TestVisible` `setFlag()` and `clearOverrides()` control flag state in memory.         |
| `testDeclarativeActiveAndInactiveFlags`     | AC-3, AC-5           | Active `Feature_Flag__mdt` returns `true` (case-insensitive); inactive returns `false`. |
| `testPermissionScopedFeatureFlag`           | AC-3, AC-5           | Enforces `Custom_Permission__c` (granted, denied, and invalid permission fail-closed).  |
| `testGetAllFlagsMergesMetadataAndOverrides` | AC-3, AC-5           | `getAllFlags()` merges metadata records and in-memory test overrides.                   |
| `testBulkLoopZeroSoqlQueries`               | AC-4, AC-5           | 250 consecutive `isEnabled()` calls consume `0` SOQL queries.                           |

### 7.3 `TriggerHandlerTest.cls` (Additions)

| Test Method                                | Acceptance Criterion | Verified Behavior                                                                                                         |
| :----------------------------------------- | :------------------- | :------------------------------------------------------------------------------------------------------------------------ |
| `testBypassManagerProgrammaticIntegration` | AC-1, AC-2, AC-5     | `TriggerHandler.run()` skips dispatch when `BypassManager.bypass()` is active and resumes after `clearAllBypasses()`.     |
| `testBypassManagerDeclarativeIntegration`  | AC-1, AC-2, AC-5     | `TriggerHandler.run()` skips dispatch when active `Trigger_Bypass__mdt` matches and resumes after `clearTestOverrides()`. |

---

## 8. Deployment & Operations Checklist

### 8.1 Metadata Components Inventory (`force-app/main/default/`)

- [x] `objects/Trigger_Bypass__mdt/Trigger_Bypass__mdt.object-meta.xml`
- [x] `objects/Trigger_Bypass__mdt/fields/Handler_Name__c.field-meta.xml`
- [x] `objects/Trigger_Bypass__mdt/fields/Is_Active__c.field-meta.xml`
- [x] `objects/Trigger_Bypass__mdt/fields/Bypass_All__c.field-meta.xml`
- [x] `objects/Trigger_Bypass__mdt/fields/Custom_Permission__c.field-meta.xml`
- [x] `objects/Trigger_Bypass__mdt/fields/Description__c.field-meta.xml`
- [x] `objects/Feature_Flag__mdt/Feature_Flag__mdt.object-meta.xml`
- [x] `objects/Feature_Flag__mdt/fields/Is_Active__c.field-meta.xml`
- [x] `objects/Feature_Flag__mdt/fields/Custom_Permission__c.field-meta.xml`
- [x] `objects/Feature_Flag__mdt/fields/Description__c.field-meta.xml`
- [x] `classes/BypassManager.cls` & `.cls-meta.xml`
- [x] `classes/BypassManagerTest.cls` & `.cls-meta.xml`
- [x] `classes/FeatureFlag.cls` & `.cls-meta.xml`
- [x] `classes/FeatureFlagTest.cls` & `.cls-meta.xml`
- [x] `classes/TriggerHandler.cls`
- [x] `classes/TriggerHandlerTest.cls`

### 8.2 Deployment Commands

```bash
# Deploy via manifest
sf project deploy start \
    --manifest manifest/package.xml \
    --target-org my-org \
    --test-level RunLocalTests

# Or run targeted Apex unit tests
sf apex run test \
    --tests TriggerHandlerTest \
    --tests BypassManagerTest \
    --tests FeatureFlagTest \
    --wait 10 \
    --result-format human
```

### 8.3 Post-Deployment Configuration Steps

1. In **Setup → Custom Metadata Types → Trigger Bypass**, create records as needed (e.g., `DeveloperName = 'All'` with `Bypass_All__c = true` for maintenance windows, or handler-specific records scoped to a Custom Permission for integration users).
2. In **Setup → Custom Metadata Types → Feature Flag**, create records keyed by `DeveloperName` (e.g., `New_Lead_Routing`) with `Is_Active__c = true` and optional `Custom_Permission__c` for phased rollouts.
