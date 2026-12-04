# Functional Specification: Declarative Bypass & Feature Flags (#2)

## 1. User Stories

- **As a** Salesforce System Administrator / Release Manager
    - **I want to** enable or disable specific triggers (or all triggers) and toggle business features declaratively without deploying Apex code
    - **So that** I can safely perform bulk data loads, isolate production hotfixes, or roll out new CRM capabilities by user/permission with zero downtime.
- **As a** Salesforce Developer
    - **I want** a centralized, governor-limit-safe API to check trigger bypasses and feature flags (with test-safe overrides)
    - **So that** trigger handlers and business services respect admin configurations automatically without incurring repeated SOQL queries.

## 2. Business Rules & Functional Behavior

- **Declarative Trigger Bypass**:
    - Admins can configure bypass rules declaratively per trigger handler name (or globally for all triggers) via configuration metadata, and optionally grant bypass via user permissions (e.g., for dedicated integration or data-migration users).
    - Existing programmatic in-memory bypasses (`TriggerHandler.bypass(...)`) must continue to work seamlessly alongside declarative bypasses.
- **Declarative Feature Flags**:
    - Admins can enable or disable named business features declaratively (defaulting safely to disabled when a flag is missing or inactive).
    - Feature flags can optionally be scoped to users holding a specific permission so new features can be piloted to a subset of users before org-wide rollout.
- **Performance & Caching**:
    - Configuration lookups must be cached per transaction so repeated checks in bulk loops (200+ records) consume zero additional SOQL queries.
- **Testability**:
    - Automated tests must be able to simulate active/inactive bypasses and feature flags in memory without depending on org-specific metadata records.

## 3. Acceptance Criteria (Given / When / Then)

1. **AC-1 (Declarative Trigger Bypass)**:
    - **Given** an Admin configures an active declarative bypass for a specific trigger handler (or grants the bypass permission to the running user)
    - **When** DML executes on that object
    - **Then** the trigger handler skips execution without requiring any code change or deployment.
2. **AC-2 (Programmatic Bypass Compatibility)**:
    - **Given** a developer calls `TriggerHandler.bypass('AccountTriggerHandler')` in Apex
    - **When** the trigger runs
    - **Then** the programmatic bypass continues to work as before, independent of declarative settings.
3. **AC-3 (Feature Flag Evaluation)**:
    - **Given** a feature flag is configured as active (and optionally restricted by a permission)
    - **When** business logic evaluates `FeatureFlag.isEnabled('My_Feature')`
    - **Then** it returns `true` only when the flag is active and the running user meets any configured permission requirement, and `false` if the flag does not exist or is inactive.
4. **AC-4 (Transaction Caching & Bulk Safety)**:
    - **Given** a bulk transaction evaluates a bypass or feature flag 200+ times
    - **When** the transaction executes
    - **Then** configuration metadata is loaded at most once per transaction (0 additional SOQL queries on repeated calls).
5. **AC-5 (Automated Tests & Documentation)**:
    - **Given** the new bypass and feature flag components
    - **When** tests and formatting checks run
    - **Then** unit tests cover active/inactive flags, permission-scoped flags, trigger bypass integration, unknown flags, and transaction caching, and `README.md` is updated.

## 4. Open Technical Questions for `sfdc-architect`

- Author the Technical Solution Blueprint at `docs/architecture/declarative-bypass-and-feature-flags-blueprint.md` specifying:
    - Custom Metadata Types (`Trigger_Bypass__mdt`, `Feature_Flag__mdt`) and their fields.
    - `BypassManager.cls` and `FeatureFlag.cls` APIs, static caching, and `@TestVisible` override hooks.
    - Exact integration point in `TriggerHandler.cls` (`validateRun()`).
    - `manifest/package.xml` and `README.md` updates, plus test plan.
