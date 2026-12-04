/**
 * @description Comprehensive unit tests for FeatureFlag covering fail-closed
 * defaults, in-memory overrides, declarative Feature_Flag__mdt records,
 * Custom Permission scoping, getAllFlags(), and zero-SOQL bulk caching.
 *
 * @author PHAT NGUYEN
 * @group Tests
 */
@IsTest
private class FeatureFlagTest {
    @IsTest
    static void testBlankNullAndUnknownFlagReturnsFalse() {
        FeatureFlag.clearOverrides();
        FeatureFlag.setTestFlagRecords(new List<Feature_Flag__mdt>());

        Assert.isFalse(
            FeatureFlag.isEnabled(null),
            'Null flag name must return false'
        );
        Assert.isFalse(
            FeatureFlag.isEnabled(''),
            'Blank flag name must return false'
        );
        Assert.isFalse(
            FeatureFlag.isEnabled('   '),
            'Whitespace flag name must return false'
        );
        Assert.isFalse(
            FeatureFlag.isEnabled('Unknown_Feature_Flag'),
            'Missing flag must fail closed and return false'
        );

        FeatureFlag.clearOverrides();
    }

    @IsTest
    static void testFlagOverridesAndClear() {
        FeatureFlag.clearOverrides();

        FeatureFlag.setFlag('Beta_Routing', true);
        Assert.isTrue(
            FeatureFlag.isEnabled('Beta_Routing'),
            'Override set to true must return true'
        );

        FeatureFlag.setFlag('Beta_Routing', false);
        Assert.isFalse(
            FeatureFlag.isEnabled('Beta_Routing'),
            'Override set to false must return false'
        );

        FeatureFlag.clearOverrides();
        FeatureFlag.setTestFlagRecords(new List<Feature_Flag__mdt>());
        Assert.isFalse(
            FeatureFlag.isEnabled('Beta_Routing'),
            'Cleared override must fall back to metadata (false when missing)'
        );
        FeatureFlag.clearOverrides();
    }

    @IsTest
    static void testDeclarativeActiveAndInactiveFlags() {
        FeatureFlag.clearOverrides();

        Feature_Flag__mdt activeFlag = new Feature_Flag__mdt(
            DeveloperName = 'New_Lead_Routing',
            Is_Active__c = true
        );
        Feature_Flag__mdt inactiveFlag = new Feature_Flag__mdt(
            DeveloperName = 'Legacy_Sync',
            Is_Active__c = false
        );
        FeatureFlag.setTestFlagRecords(
            new List<Feature_Flag__mdt>{ activeFlag, inactiveFlag }
        );

        Assert.isTrue(
            FeatureFlag.isEnabled('New_Lead_Routing'),
            'Active flag without permission restriction must return true'
        );
        Assert.isTrue(
            FeatureFlag.isEnabled('new_lead_routing'),
            'Flag lookup must be case-insensitive'
        );
        Assert.isFalse(
            FeatureFlag.isEnabled('Legacy_Sync'),
            'Inactive flag must return false'
        );

        FeatureFlag.clearOverrides();
    }

    @IsTest
    static void testPermissionScopedFeatureFlag() {
        FeatureFlag.clearOverrides();

        Feature_Flag__mdt pilotFlag = new Feature_Flag__mdt(
            DeveloperName = 'Pilot_AI_Scoring',
            Is_Active__c = true,
            Custom_Permission__c = 'Access_AI_Scoring'
        );
        FeatureFlag.setTestFlagRecords(
            new List<Feature_Flag__mdt>{ pilotFlag }
        );

        FeatureFlag.setTestPermission('Access_AI_Scoring', false);
        Assert.isFalse(
            FeatureFlag.isEnabled('Pilot_AI_Scoring'),
            'Flag must return false when user lacks Custom Permission'
        );

        FeatureFlag.setTestPermission('Access_AI_Scoring', true);
        Assert.isTrue(
            FeatureFlag.isEnabled('Pilot_AI_Scoring'),
            'Flag must return true when user holds Custom Permission'
        );

        // Undeployed / invalid permission name must fail closed
        FeatureFlag.clearOverrides();
        Feature_Flag__mdt invalidPermFlag = new Feature_Flag__mdt(
            DeveloperName = 'Invalid_Perm_Flag',
            Is_Active__c = true,
            Custom_Permission__c = 'Non_Existent_Perm_XYZ_999'
        );
        FeatureFlag.setTestFlagRecords(
            new List<Feature_Flag__mdt>{ invalidPermFlag }
        );
        Assert.isFalse(
            FeatureFlag.isEnabled('Invalid_Perm_Flag'),
            'Invalid or unassigned Custom Permission must fail closed'
        );

        FeatureFlag.clearOverrides();
    }

    @IsTest
    static void testGetAllFlagsMergesMetadataAndOverrides() {
        FeatureFlag.clearOverrides();

        Feature_Flag__mdt flagA = new Feature_Flag__mdt(
            DeveloperName = 'Feature_A',
            Is_Active__c = true
        );
        Feature_Flag__mdt flagB = new Feature_Flag__mdt(
            DeveloperName = 'Feature_B',
            Is_Active__c = false
        );
        FeatureFlag.setTestFlagRecords(
            new List<Feature_Flag__mdt>{ flagA, flagB }
        );
        FeatureFlag.setFlag('Feature_B', true);
        FeatureFlag.setFlag('Feature_C', true);

        Map<String, Boolean> flags = FeatureFlag.getAllFlags();
        Assert.isTrue(
            flags.get('Feature_A'),
            'Feature_A should be true from metadata'
        );
        Assert.isTrue(
            flags.get('Feature_B'),
            'Feature_B should be true from override'
        );
        Assert.isTrue(
            flags.get('Feature_C'),
            'Feature_C should be included from override'
        );

        FeatureFlag.clearOverrides();
    }

    @IsTest
    static void testBulkLoopZeroSoqlQueries() {
        FeatureFlag.clearOverrides();

        Integer queriesBefore = Limits.getQueries();
        for (Integer i = 0; i < 250; i++) {
            FeatureFlag.isEnabled('Non_Existent_Flag');
        }
        Integer queriesAfter = Limits.getQueries();

        Assert.areEqual(
            queriesBefore,
            queriesAfter,
            '250+ FeatureFlag.isEnabled calls must consume 0 SOQL queries'
        );
    }
}
