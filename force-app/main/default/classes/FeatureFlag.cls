/**
 * @description Zero-SOQL declarative feature flag evaluator backed by
 * `Feature_Flag__mdt` Custom Metadata and optional Custom Permission scoping.
 * Fails closed (`false`) for missing, blank, or inactive flags.
 *
 * @author PHAT NGUYEN
 * @group Core Framework
 */
public inherited sharing class FeatureFlag {
    private static Map<String, Feature_Flag__mdt> cachedFlagMap;

    @TestVisible
    private static Map<String, Boolean> flagOverrides = new Map<String, Boolean>();
    @TestVisible
    private static List<Feature_Flag__mdt> testFlagRecords;
    @TestVisible
    private static Map<String, Boolean> testPermissionOverrides = new Map<String, Boolean>();

    /**
     * @description Evaluates whether the named feature flag is enabled for the
     * running user. Checks in-memory `@TestVisible` overrides first, then
     * `Feature_Flag__mdt` metadata and optional `Custom_Permission__c`.
     * @param flagName The `DeveloperName` of the `Feature_Flag__mdt` record.
     * @return Boolean True if the flag is active and the user meets any permission requirement.
     */
    public static Boolean isEnabled(String flagName) {
        if (String.isBlank(flagName)) {
            return false;
        }

        if (flagOverrides.containsKey(flagName)) {
            return flagOverrides.get(flagName) == true;
        }

        Feature_Flag__mdt record = resolveFlagRecord(flagName);
        if (record == null || record.Is_Active__c != true) {
            return false;
        }

        if (String.isNotBlank(record.Custom_Permission__c)) {
            return hasPermission(record.Custom_Permission__c);
        }

        return true;
    }

    /**
     * @description Evaluates all configured feature flags (and any active test
     * overrides) for the running user.
     * @return Map<String, Boolean> Map of flag DeveloperName to enabled status.
     */
    public static Map<String, Boolean> getAllFlags() {
        Set<String> allKeys = new Set<String>();
        if (testFlagRecords != null) {
            for (Feature_Flag__mdt record : testFlagRecords) {
                if (String.isNotBlank(record.DeveloperName)) {
                    allKeys.add(record.DeveloperName);
                }
            }
        } else {
            allKeys.addAll(getCachedFlagMap().keySet());
        }

        allKeys.addAll(flagOverrides.keySet());

        Map<String, Boolean> result = new Map<String, Boolean>();
        for (String key : allKeys) {
            result.put(key, isEnabled(key));
        }
        return result;
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Test Isolation Hooks
    // ─────────────────────────────────────────────────────────────────────────

    @TestVisible
    private static void setFlag(String flagName, Boolean isEnabled) {
        if (String.isNotBlank(flagName)) {
            flagOverrides.put(flagName, isEnabled == true);
        }
    }

    @TestVisible
    private static void setTestFlagRecords(List<Feature_Flag__mdt> records) {
        testFlagRecords = records;
    }

    @TestVisible
    private static void setTestPermission(
        String permissionName,
        Boolean isGranted
    ) {
        if (String.isNotBlank(permissionName)) {
            testPermissionOverrides.put(permissionName, isGranted == true);
        }
    }

    @TestVisible
    private static void clearOverrides() {
        flagOverrides.clear();
        testFlagRecords = null;
        testPermissionOverrides.clear();
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Internal Helpers
    // ─────────────────────────────────────────────────────────────────────────

    private static Feature_Flag__mdt resolveFlagRecord(String flagName) {
        if (testFlagRecords != null) {
            for (Feature_Flag__mdt record : testFlagRecords) {
                if (flagName.equalsIgnoreCase(record.DeveloperName)) {
                    return record;
                }
            }
            return null;
        }
        return Feature_Flag__mdt.getInstance(flagName);
    }

    private static Map<String, Feature_Flag__mdt> getCachedFlagMap() {
        if (cachedFlagMap == null) {
            cachedFlagMap = Feature_Flag__mdt.getAll();
        }
        return cachedFlagMap;
    }

    private static Boolean hasPermission(String permissionName) {
        if (String.isBlank(permissionName)) {
            return false;
        }
        if (testPermissionOverrides.containsKey(permissionName)) {
            return testPermissionOverrides.get(permissionName) == true;
        }
        try {
            return FeatureManagement.checkPermission(permissionName);
        } catch (Exception ex) {
            return false;
        }
    }
}
