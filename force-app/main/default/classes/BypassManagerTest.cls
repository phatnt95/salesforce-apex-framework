/**
 * @description Comprehensive unit tests for BypassManager covering programmatic
 * bypasses, declarative Trigger_Bypass__mdt evaluation, Custom Permission scoping,
 * fail-closed defaults, and zero-SOQL bulk caching.
 *
 * @author PHAT NGUYEN
 * @group Tests
 */
@IsTest
private class BypassManagerTest {
    @IsTest
    static void testBlankAndNullHandlerNameReturnsFalse() {
        BypassManager.clearAllBypasses();
        BypassManager.clearTestOverrides();

        BypassManager.bypassAll();
        Assert.isFalse(
            BypassManager.isBypassed(null),
            'Null handler name must return false even when bypassAll is active'
        );
        Assert.isFalse(
            BypassManager.isBypassed(''),
            'Blank handler name must return false even when bypassAll is active'
        );
        Assert.isFalse(
            BypassManager.isBypassed('   '),
            'Whitespace handler name must return false'
        );
        BypassManager.clearAllBypasses();
    }

    @IsTest
    static void testProgrammaticBypassAndClear() {
        BypassManager.clearAllBypasses();
        BypassManager.clearTestOverrides();
        BypassManager.setTestBypassRecords(new List<Trigger_Bypass__mdt>());

        Assert.isFalse(
            BypassManager.isBypassed('AccountTriggerHandler'),
            'Handler should not be bypassed initially'
        );

        BypassManager.bypass('AccountTriggerHandler');
        Assert.isTrue(
            BypassManager.isBypassed('AccountTriggerHandler'),
            'Handler should be bypassed after bypass()'
        );
        Assert.isFalse(
            BypassManager.isBypassed('ContactTriggerHandler'),
            'Other handlers should remain unaffected'
        );

        BypassManager.clearBypass('AccountTriggerHandler');
        Assert.isFalse(
            BypassManager.isBypassed('AccountTriggerHandler'),
            'Handler should not be bypassed after clearBypass()'
        );

        // Safe no-op on null/blank
        BypassManager.bypass(null);
        BypassManager.clearBypass(null);
        BypassManager.clearTestOverrides();
    }

    @IsTest
    static void testProgrammaticBypassAllAndClearAll() {
        BypassManager.clearAllBypasses();
        BypassManager.setTestBypassRecords(new List<Trigger_Bypass__mdt>());

        BypassManager.bypassAll();
        Assert.isTrue(
            BypassManager.isBypassed('AccountTriggerHandler'),
            'bypassAll() must bypass any valid handler name'
        );
        Assert.isTrue(
            BypassManager.isBypassed('OpportunityTriggerHandler'),
            'bypassAll() must bypass all handlers'
        );

        BypassManager.clearBypassAll();
        Assert.isFalse(
            BypassManager.isBypassed('AccountTriggerHandler'),
            'clearBypassAll() must reinstate handlers'
        );

        BypassManager.bypassAll();
        BypassManager.bypass('AccountTriggerHandler');
        BypassManager.clearAllBypasses();
        Assert.isFalse(
            BypassManager.isBypassed('AccountTriggerHandler'),
            'clearAllBypasses() must clear both global and handler-specific bypasses'
        );
        BypassManager.clearTestOverrides();
    }

    @IsTest
    static void testDeclarativeHandlerBypassCaseInsensitive() {
        BypassManager.clearAllBypasses();
        BypassManager.clearTestOverrides();

        Trigger_Bypass__mdt rule = new Trigger_Bypass__mdt(
            DeveloperName = 'Account_Bypass',
            Handler_Name__c = 'AccountTriggerHandler',
            Is_Active__c = true,
            Bypass_All__c = false
        );
        BypassManager.setTestBypassRecords(
            new List<Trigger_Bypass__mdt>{ rule }
        );

        Assert.isTrue(
            BypassManager.isBypassed('AccountTriggerHandler'),
            'Exact handler name should be bypassed'
        );
        Assert.isTrue(
            BypassManager.isBypassed('accounttriggerhandler'),
            'Handler name matching must be case-insensitive'
        );
        Assert.isFalse(
            BypassManager.isBypassed('ContactTriggerHandler'),
            'Non-matching handler must not be bypassed'
        );

        BypassManager.clearTestOverrides();
    }

    @IsTest
    static void testInactiveDeclarativeBypassIgnored() {
        BypassManager.clearAllBypasses();
        BypassManager.clearTestOverrides();

        Trigger_Bypass__mdt inactiveRule = new Trigger_Bypass__mdt(
            DeveloperName = 'Inactive_Rule',
            Handler_Name__c = 'AccountTriggerHandler',
            Is_Active__c = false,
            Bypass_All__c = true
        );
        BypassManager.setTestBypassRecords(
            new List<Trigger_Bypass__mdt>{ inactiveRule }
        );

        Assert.isFalse(
            BypassManager.isBypassed('AccountTriggerHandler'),
            'Inactive CMDT bypass record must be ignored'
        );

        BypassManager.clearTestOverrides();
    }

    @IsTest
    static void testDeclarativeGlobalBypassViaCheckboxAndDeveloperName() {
        BypassManager.clearAllBypasses();
        BypassManager.clearTestOverrides();

        Trigger_Bypass__mdt globalByCheckbox = new Trigger_Bypass__mdt(
            DeveloperName = 'Data_Load_Window',
            Is_Active__c = true,
            Bypass_All__c = true
        );
        BypassManager.setTestBypassRecords(
            new List<Trigger_Bypass__mdt>{ globalByCheckbox }
        );
        Assert.isTrue(
            BypassManager.isBypassed('AnyTriggerHandler'),
            'Bypass_All__c = true must bypass all handlers'
        );

        Trigger_Bypass__mdt globalByName = new Trigger_Bypass__mdt(
            DeveloperName = 'All',
            Is_Active__c = true,
            Bypass_All__c = false
        );
        BypassManager.setTestBypassRecords(
            new List<Trigger_Bypass__mdt>{ globalByName }
        );
        Assert.isTrue(
            BypassManager.isBypassed('AnyOtherHandler'),
            'DeveloperName = All must bypass all handlers'
        );

        BypassManager.clearTestOverrides();
    }

    @IsTest
    static void testPermissionScopedBypass() {
        BypassManager.clearAllBypasses();
        BypassManager.clearTestOverrides();

        Trigger_Bypass__mdt permRule = new Trigger_Bypass__mdt(
            DeveloperName = 'Integration_Bypass',
            Handler_Name__c = 'AccountTriggerHandler',
            Is_Active__c = true,
            Bypass_All__c = false,
            Custom_Permission__c = 'Bypass_Account_Trigger'
        );
        BypassManager.setTestBypassRecords(
            new List<Trigger_Bypass__mdt>{ permRule }
        );

        BypassManager.setTestPermission('Bypass_Account_Trigger', false);
        Assert.isFalse(
            BypassManager.isBypassed('AccountTriggerHandler'),
            'User without Custom Permission must NOT be bypassed'
        );

        BypassManager.setTestPermission('Bypass_Account_Trigger', true);
        Assert.isTrue(
            BypassManager.isBypassed('AccountTriggerHandler'),
            'User with Custom Permission MUST be bypassed'
        );

        // Undeployed / invalid permission name must fail closed (return false)
        BypassManager.clearTestOverrides();
        Trigger_Bypass__mdt invalidPermRule = new Trigger_Bypass__mdt(
            DeveloperName = 'Invalid_Perm_Bypass',
            Handler_Name__c = 'AccountTriggerHandler',
            Is_Active__c = true,
            Custom_Permission__c = 'Non_Existent_Perm_XYZ_999'
        );
        BypassManager.setTestBypassRecords(
            new List<Trigger_Bypass__mdt>{ invalidPermRule }
        );
        Assert.isFalse(
            BypassManager.isBypassed('AccountTriggerHandler'),
            'Invalid or unassigned Custom Permission must fail closed'
        );

        BypassManager.clearTestOverrides();
    }

    @IsTest
    static void testBulkLoopZeroSoqlQueries() {
        BypassManager.clearAllBypasses();
        BypassManager.clearTestOverrides();

        Integer queriesBefore = Limits.getQueries();
        for (Integer i = 0; i < 250; i++) {
            BypassManager.isBypassed('AccountTriggerHandler');
        }
        Integer queriesAfter = Limits.getQueries();

        Assert.areEqual(
            queriesBefore,
            queriesAfter,
            '250+ BypassManager.isBypassed calls must consume 0 SOQL queries'
        );
    }
}
