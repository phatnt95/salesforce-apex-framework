/**
 * @description       : Framework to build dynamic SOQL using Builder Pattern
 * @author            : PHAT NGUYEN
 * @group             :
 * @last modified on  : 2026-12-04
 * @last modified by  : PHAT NGUYEN
 **/
public inherited sharing class SOQLBuilder {
    public class SOQLBuilderException extends Exception {
    }
    private Set<String> selectFields;
    private String sObjectName;
    private List<String> whereConditions;
    private String orderByClause;
    private Integer limitCount;
    private Integer offsetCount;
    private Boolean isSecurityEnforced;
    private Boolean isUserMode;
    private Boolean isForUpdate;
    private Map<String, Object> bindMap;

    public SOQLBuilder(String sObjectName) {
        if (String.isBlank(sObjectName)) {
            throw new SOQLBuilderException('SObject name cannot be blank.');
        }
        this.sObjectName = sObjectName.trim();
        this.selectFields = new Set<String>();
        this.whereConditions = new List<String>();
        this.bindMap = new Map<String, Object>();
        this.isSecurityEnforced = false;
        this.isUserMode = false;
        this.isForUpdate = false;
    }

    public SOQLBuilder(Schema.SObjectType sObjectType) {
        this(validateSObjectType(sObjectType));
    }

    private static String validateSObjectType(Schema.SObjectType sObjectType) {
        if (sObjectType == null) {
            throw new SOQLBuilderException('SObjectType cannot be null.');
        }
        return sObjectType.getDescribe().getName();
    }

    public SOQLBuilder selectField(String field) {
        if (String.isNotBlank(field)) {
            this.selectFields.add(field.trim());
        }
        return this;
    }

    public SOQLBuilder selectFields(String fields) {
        if (String.isNotBlank(fields)) {
            for (String f : fields.split(',')) {
                if (String.isNotBlank(f)) {
                    this.selectFields.add(f.trim());
                }
            }
        }
        return this;
    }

    public SOQLBuilder selectFields(List<String> fields) {
        if (fields != null) {
            for (String f : fields) {
                if (String.isNotBlank(f)) {
                    this.selectFields.add(f.trim());
                }
            }
        }
        return this;
    }

    public SOQLBuilder selectFields(Set<String> fields) {
        if (fields != null) {
            for (String f : fields) {
                if (String.isNotBlank(f)) {
                    this.selectFields.add(f.trim());
                }
            }
        }
        return this;
    }

    public SOQLBuilder selectFields(Schema.FieldSet fieldSet) {
        if (fieldSet != null) {
            for (Schema.FieldSetMember fsm : fieldSet.getFields()) {
                this.selectFields.add(fsm.getFieldPath());
            }
        }
        return this;
    }

    public SOQLBuilder selectSubQuery(SOQLBuilder subQueryBuilder) {
        if (subQueryBuilder != null) {
            this.selectFields.add('(' + subQueryBuilder.build() + ')');
        }
        return this;
    }

    public SOQLBuilder whereCondition(String condition) {
        if (String.isNotBlank(condition)) {
            this.whereConditions.add(condition.trim());
        }
        return this;
    }

    public SOQLBuilder orderBy(String orderByClause) {
        this.orderByClause = orderByClause;
        return this;
    }

    public SOQLBuilder setLimit(Integer limitCount) {
        if (limitCount != null && limitCount < 0) {
            throw new SOQLBuilderException(
                'Limit count must be greater than or equal to zero.'
            );
        }
        this.limitCount = limitCount;
        return this;
    }

    public SOQLBuilder setOffset(Integer offsetCount) {
        if (offsetCount != null && offsetCount < 0) {
            throw new SOQLBuilderException(
                'Offset count must be greater than or equal to zero.'
            );
        }
        this.offsetCount = offsetCount;
        return this;
    }

    public SOQLBuilder withSecurityEnforced() {
        this.isSecurityEnforced = true;
        return this;
    }

    public SOQLBuilder withUserMode() {
        this.isUserMode = true;
        return this;
    }

    /**
     * Appends FOR UPDATE to the built SOQL query to lock selected records.
     * @return SOQLBuilder Fluent reference to this builder.
     */
    public SOQLBuilder forUpdate() {
        this.isForUpdate = true;
        return this;
    }

    public SOQLBuilder bind(String key, Object value) {
        if (String.isNotBlank(key)) {
            this.bindMap.put(key, value);
        }
        return this;
    }

    public SOQLBuilder bind(Map<String, Object> binds) {
        if (binds != null) {
            this.bindMap.putAll(binds);
        }
        return this;
    }

    public static String sanitize(String input) {
        return String.isBlank(input) ? input : String.escapeSingleQuotes(input);
    }

    /**
     * Escapes LIKE wildcard characters (\, %, _) so user-provided search terms
     * are matched literally when used inside a bound LIKE pattern.
     * @param input Raw search term.
     * @return String Escaped search term.
     */
    public static String escapeLike(String input) {
        if (String.isBlank(input)) {
            return input;
        }
        return input.replace('\\', '\\\\')
            .replace('%', '\\%')
            .replace('_', '\\_');
    }

    public static String formatIds(Set<Id> ids) {
        if (ids == null || ids.isEmpty()) {
            throw new SOQLBuilderException(
                'Cannot format empty Id collection for SOQL IN clause.'
            );
        }
        List<String> quoted = new List<String>();
        for (Id recordId : ids) {
            if (recordId != null) {
                quoted.add(
                    '\'' +
                        String.escapeSingleQuotes(String.valueOf(recordId)) +
                        '\''
                );
            }
        }
        if (quoted.isEmpty()) {
            throw new SOQLBuilderException(
                'Cannot format empty Id collection for SOQL IN clause.'
            );
        }
        return '(' + String.join(quoted, ', ') + ')';
    }

    public static String formatIds(List<Id> ids) {
        if (ids == null || ids.isEmpty()) {
            throw new SOQLBuilderException(
                'Cannot format empty Id collection for SOQL IN clause.'
            );
        }
        return formatIds(new Set<Id>(ids));
    }

    public String build() {
        if (String.isBlank(this.sObjectName)) {
            throw new SOQLBuilderException('SObject name cannot be blank.');
        }
        String query = 'SELECT ';
        if (this.selectFields.isEmpty()) {
            query += 'Id';
        } else {
            List<String> fieldsList = new List<String>(this.selectFields);
            query += String.join(fieldsList, ', ');
        }

        query += ' FROM ' + this.sObjectName;

        if (!this.whereConditions.isEmpty()) {
            query += ' WHERE ' + String.join(this.whereConditions, ' AND ');
        }

        if (this.isSecurityEnforced && !this.isUserMode) {
            query += ' WITH SECURITY_ENFORCED';
        }

        if (String.isNotBlank(this.orderByClause)) {
            query += ' ORDER BY ' + this.orderByClause;
        }

        if (this.limitCount != null) {
            query += ' LIMIT ' + this.limitCount;
        }

        if (this.offsetCount != null) {
            query += ' OFFSET ' + this.offsetCount;
        }

        if (this.isForUpdate) {
            query += ' FOR UPDATE';
        }

        return query;
    }

    /**
     * Executes a COUNT() query using the configured WHERE conditions, bind variables,
     * and sharing/access level, omitting selectFields, ORDER BY, LIMIT, OFFSET, and FOR UPDATE.
     * @return Integer Total number of matching records.
     */
    public Integer executeCount() {
        String query = buildCountQuery();
        if (!this.bindMap.isEmpty()) {
            AccessLevel access = this.isUserMode
                ? AccessLevel.USER_MODE
                : AccessLevel.SYSTEM_MODE;
            return Database.countQueryWithBinds(query, this.bindMap, access);
        }
        if (this.isUserMode) {
            return Database.countQuery(query, AccessLevel.USER_MODE);
        }
        return Database.countQuery(query);
    }

    private String buildCountQuery() {
        if (String.isBlank(this.sObjectName)) {
            throw new SOQLBuilderException('SObject name cannot be blank.');
        }
        String query = 'SELECT COUNT() FROM ' + this.sObjectName;
        if (!this.whereConditions.isEmpty()) {
            query += ' WHERE ' + String.join(this.whereConditions, ' AND ');
        }
        if (this.isSecurityEnforced && !this.isUserMode) {
            query += ' WITH SECURITY_ENFORCED';
        }
        return query;
    }

    public List<SObject> execute() {
        String query = build();
        if (!this.bindMap.isEmpty()) {
            AccessLevel access = this.isUserMode
                ? AccessLevel.USER_MODE
                : AccessLevel.SYSTEM_MODE;
            return Database.queryWithBinds(query, this.bindMap, access);
        }
        if (this.isUserMode) {
            return Database.query(query, AccessLevel.USER_MODE);
        } else {
            return Database.query(query);
        }
    }
}
