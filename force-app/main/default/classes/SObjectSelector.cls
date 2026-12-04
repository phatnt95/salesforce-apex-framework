/**
 * @description       : Abstract base class for all SObject Selector classes.
 *                      All queries MUST be constructed via SOQLBuilder.
 *                      Extend this class and implement getSObjectType() and getDefaultFields()
 *                      to create a concrete selector for a specific SObject.
 *
 *                      Usage example:
 *                        public class AccountSelector extends SObjectSelector {
 *                            public override Schema.SObjectType getSObjectType() {
 *                                return Account.SObjectType;
 *                            }
 *                            public override List<String> getDefaultFields() {
 *                                return new List<String>{ 'Id', 'Name', 'Industry', 'AnnualRevenue' };
 *                            }
 *                            public List<Account> selectByIndustry(String industry) {
 *                                return (List<Account>) newQueryBuilder()
 *                                    .whereCondition('Industry = \'' + SOQLBuilder.sanitize(industry) + '\'')
 *                                    .execute();
 *                            }
 *                        }
 *
 * @author            : PHAT NGUYEN
 * @group             :
 * @last modified on  : 2026-12-04
 * @last modified by  : PHAT NGUYEN
 **/
public inherited sharing abstract class SObjectSelector {
    public class SelectorException extends Exception {
    }

    public static final Integer DEFAULT_QUERY_LIMIT = 2000;
    private Boolean isUserMode = false;

    // ─────────────────────────────────────────────────────────────────────────
    // Abstract methods — must be implemented by subclasses
    // ─────────────────────────────────────────────────────────────────────────

    /**
     * Returns the SObjectType this selector is responsible for.
     * Example: return Account.SObjectType;
     */
    public abstract Schema.SObjectType getSObjectType();

    /**
     * Returns the default fields to include in every query.
     * Must always include 'Id' at minimum.
     * Example: return new List<String>{ 'Id', 'Name' };
     */
    public abstract List<String> getDefaultFields();

    // ─────────────────────────────────────────────────────────────────────────
    // SObjectSelector — concrete implementations
    // ─────────────────────────────────────────────────────────────────────────

    /**
     * Configures this selector instance to execute subsequent queries in AccessLevel.USER_MODE.
     * @return SObjectSelector Fluent reference to this selector.
     */
    public SObjectSelector withUserMode() {
        this.isUserMode = true;
        return this;
    }

    /**
     * Selects all records of the SObject type using the default fields,
     * capped at DEFAULT_QUERY_LIMIT rows.
     * @return List<SObject>
     */
    public List<SObject> selectAll() {
        return selectAll(DEFAULT_QUERY_LIMIT);
    }

    /**
     * Selects records of the SObject type using the default fields up to limitCount rows.
     * @param limitCount Maximum number of rows to return (defaults to DEFAULT_QUERY_LIMIT if null).
     * @return List<SObject>
     */
    public List<SObject> selectAll(Integer limitCount) {
        if (limitCount != null && limitCount < 0) {
            throw new SelectorException(
                'Limit count must be greater than or equal to zero.'
            );
        }
        Integer effectiveLimit = limitCount != null
            ? limitCount
            : DEFAULT_QUERY_LIMIT;
        return newQueryBuilder().setLimit(effectiveLimit).execute();
    }

    /**
     * Selects records matching the given set of Ids using the default fields.
     * @param ids Set of record Ids to query.
     * @return List<SObject>
     */
    public List<SObject> selectById(Set<Id> ids) {
        if (ids == null || ids.isEmpty()) {
            return new List<SObject>();
        }
        return newQueryBuilder()
            .whereCondition('Id IN :ids')
            .bind('ids', ids)
            .execute();
    }

    /**
     * Selects records matching the given set of Ids and returns them keyed by Id.
     * Returns an empty map with zero SOQL queries when ids is null or empty.
     * @param ids Set of record Ids to query.
     * @return Map<Id, SObject>
     */
    public Map<Id, SObject> selectMapById(Set<Id> ids) {
        if (ids == null || ids.isEmpty()) {
            return new Map<Id, SObject>();
        }
        return new Map<Id, SObject>(selectById(ids));
    }

    /**
     * Creates a new SOQLBuilder pre-loaded with the SObject name and default fields.
     * Propagates user-mode configuration if withUserMode() has been enabled.
     * Subclasses should use this as the entry point for all custom query methods.
     * @return SOQLBuilder
     */
    public SOQLBuilder newQueryBuilder() {
        validateDefaultFields();
        SOQLBuilder builder = new SOQLBuilder(getSObjectType())
            .selectFields(getDefaultFields());
        if (this.isUserMode) {
            builder.withUserMode();
        }
        return builder;
    }

    // ─────────────────────────────────────────────────────────────────────────
    // Private helpers
    // ─────────────────────────────────────────────────────────────────────────

    /**
     * Validates that the subclass returns a non-empty default fields list
     * that contains at least the 'Id' field.
     */
    private void validateDefaultFields() {
        List<String> fields = getDefaultFields();
        if (fields == null || fields.isEmpty()) {
            throw new SelectorException(
                getSObjectType().getDescribe().getName() +
                ': getDefaultFields() must return at least one field.'
            );
        }
        Boolean hasId = false;
        for (String f : fields) {
            if (f.equalsIgnoreCase('Id')) {
                hasId = true;
                break;
            }
        }
        if (!hasId) {
            throw new SelectorException(
                getSObjectType().getDescribe().getName() +
                ': getDefaultFields() must include the Id field.'
            );
        }
    }
}
