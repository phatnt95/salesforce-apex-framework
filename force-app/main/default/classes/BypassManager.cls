/**
 * @description Centralized, zero-SOQL trigger bypass manager supporting both
 * programmatic transaction-scoped bypasses and declarative Custom Metadata
 * (`Trigger_Bypass__mdt`) rules with optional Custom Permission scoping.
 *
 * @author PHAT NGUYEN
 * @group Trigger Framework
 */
public inherited sharing class BypassManager {
    private static Boolean bypassAllActive = false;
    private static Set<String> bypassedHandlers = new Set<String>();
    private static List<Trigger_Bypass__mdt> cachedBypassRecords;

    @TestVisible
    private static List<Trigger_Bypass__mdt> testBypassRecords;
    @TestVisible
    private static Map<String, Boolean> testPermissionOverrides = new Map<String, Boolean>();

    /**
     * @description Evaluates whether the specified trigger handler is bypassed
     * either programmatically or declaratively via `Trigger_Bypass__mdt`.
     * Fails closed (`false`, meaning triggers run normally) on blank input or
     * when no matching active bypass rule applies.
     * @param handlerName The Apex trigger handler class name.
     * @return Boolean True if the handler is bypassed for the current user/transaction.
     */
    public static Boolean isBypassed(String handlerName) {
        if (String.isBlank(handlerName)) {
            return false;
        }

        if (bypassAllActive || bypassedHandlers.contains(handlerName)) {
            return true;
        }

        for (Trigger_Bypass__mdt record : getBypassRecords()) {
            if (record.Is_Active__c != true) {
                continue;
            }

            Boolean isMatch =
                record.Bypass_All__c == true ||
                'All'.equalsIgnoreCase(record.DeveloperName) ||
                handlerName.equalsIgnoreCase(record.Handler_Name__c);

            if (!isMatch) {
                continue;
            }

            if (String.isBlank(record.Custom_Permission__c)) {
                return true;
            }

            if (hasPermission(record.Custom_Permission__c)) {
                return true;
            }
        }

        return false;
    }

    /**
     * @description Programmatically bypasses a specific trigger handler for the
     * remainder of the current transaction.
     * @param handlerName The Apex trigger handler class name to bypass.
     */
    public static void bypass(String handlerName) {
        if (String.isNotBlank(handlerName)) {
            bypassedHandlers.add(handlerName);
        }
    }

    /**
     * @description Clears a programmatic bypass for a specific trigger handler.
     * Safe to call if the handler is not currently bypassed.
     * @param handlerName The Apex trigger handler class name to reinstate.
     */
    public static void clearBypass(String handlerName) {
        if (String.isNotBlank(handlerName)) {
            bypassedHandlers.remove(handlerName);
        }
    }

    /**
     * @description Programmatically bypasses all trigger handlers for the
     * remainder of the current transaction.
     */
    public static void bypassAll() {
        bypassAllActive = true;
    }

    /**
     * @description Clears the programmatic global bypass flag.
     */
    public static void clearBypassAll() {
        bypassAllActive = false;
    }

    /**
     * @description Clears all programmatic handler-specific and global bypasses
     * for the current transaction.
     */
    public static void clearAllBypasses() {
        bypassAllActive = false;
        bypassedHandlers.clear();
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Test Isolation Hooks
    // ─────────────────────────────────────────────────────────────────────────

    @TestVisible
    private static void setTestBypassRecords(
        List<Trigger_Bypass__mdt> records
    ) {
        testBypassRecords = records;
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
    private static void clearTestOverrides() {
        testBypassRecords = null;
        testPermissionOverrides.clear();
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Internal Helpers
    // ─────────────────────────────────────────────────────────────────────────

    private static List<Trigger_Bypass__mdt> getBypassRecords() {
        if (testBypassRecords != null) {
            return testBypassRecords;
        }
        if (cachedBypassRecords == null) {
            cachedBypassRecords = Trigger_Bypass__mdt.getAll().values();
        }
        return cachedBypassRecords;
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
