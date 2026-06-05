/* ============================================================================
   SK-02 CAPSTONE PROJECT
   Healthcare Claims Data Warehouse for MedInsure
   PostgreSQL / DataGrip Complete Script

   BUSINESS PROBLEM:
   MedInsure currently runs claims analytics directly against a normalized OLTP
   database. Reports are slow, dashboards overload the operational database,
   finance struggles to analyze paid claims by diagnosis category, and compliance
   needs multi-year member plan history.

   WHAT THIS SCRIPT PROVIDES:
   - Synthetic OLTP source data
   - Dimensional model design notes
   - Complete warehouse DDL
   - SCD Type 2 ETL for member and provider dimensions
   - Fact table ETL for claim headers and claim lines
   - 8 analytical queries
   - Performance optimization objects
   - Data quality report

   SOURCE DATA VOLUMES GENERATED:
   - members:                  500,000
   - member_plan_history:       750,000
   - providers:                 15,000
   - provider_network_history:   22,000
   - claims:                 2,000,000
   - claim_lines:            7,500,000
   - diagnosis_codes:           12,000
   - procedure_codes:            8,500
   - plan_types:                     8

   WARNING:
   ============================================================================ */


SET client_min_messages TO WARNING;
SET synchronous_commit TO OFF;


/* ============================================================================
   DELIVERABLE 1: DIMENSIONAL MODEL DESIGN
   ----------------------------------------------------------------------------
   REQUIREMENT:
   Produce a written design document before DDL.

   GRAIN DECLARATION:
   fact_claim:
   One row per claim header. This represents one submitted healthcare claim or
   encounter at the claim summary level.

   fact_claim_line:
   One row per service line within a claim. This represents one billed medical
   procedure or service attached to a claim.

   DIMENSION LIST AND SCD DECISIONS:
   dim_date:
   Static calendar dimension. Shared by all fact tables and future fact_pharmacy.

   dim_member:
   SCD Type 2. Tracks changes to plan_id, state, and zip_code because compliance
   needs historical member plan/location history.

   dim_provider:
   SCD Type 2. Tracks changes to network_status and specialty because provider
   contract status and specialty can change over time.

   dim_diagnosis:
   SCD Type 1. ICD-10 reference data rarely changes. Updates overwrite old values.

   dim_procedure:
   SCD Type 1. CPT reference data rarely changes. Updates overwrite old values.

   dim_plan:
   SCD Type 1. Plan attributes are overwritten. Historical member-plan assignment
   is preserved in dim_member.

   FACT TABLE TYPE CLASSIFICATION:
   fact_claim:
   Transaction fact table. It stores claim-level payment and status events.

   fact_claim_line:
   Transaction fact table. It stores line-level service/procedure payment events.

   CONFORMED DIMENSIONS:
   dim_date, dim_member, dim_provider, dim_plan, dim_diagnosis, and dim_procedure
   can be reused by a future fact_pharmacy table.

   DEGENERATE DIMENSIONS:
   claim_id is stored in fact_claim and fact_claim_line.
   claim_line_number is stored in fact_claim_line.
   ============================================================================ */


/* ============================================================================
   DELIVERABLE 0: CREATE EXACT-VOLUME SYNTHETIC OLTP SOURCE DATA
   ----------------------------------------------------------------------------
   REQUIREMENT:
   Generate realistic synthetic data for all source OLTP tables.
   ============================================================================ */


DROP SCHEMA IF EXISTS med_dw CASCADE;
DROP SCHEMA IF EXISTS med_src CASCADE;

CREATE SCHEMA med_src;
CREATE SCHEMA med_dw;


/* ----------------------------------------------------------------------------
   SOURCE: plan_types
   Required volume: 8 rows
   ---------------------------------------------------------------------------- */

CREATE UNLOGGED TABLE med_src.plan_types (
    plan_id             INT PRIMARY KEY,
    plan_code           VARCHAR(20) NOT NULL,
    plan_name           VARCHAR(100) NOT NULL,
    plan_type           VARCHAR(20) NOT NULL,
    deductible_amount   NUMERIC(12,2) NOT NULL,
    oop_max_amount      NUMERIC(12,2) NOT NULL,
    metal_tier          VARCHAR(20) NOT NULL
);

INSERT INTO med_src.plan_types VALUES
(1, 'HMO-BRONZE',   'HMO Bronze Basic',      'HMO',  2500, 8500, 'Bronze'),
(2, 'HMO-SILVER',   'HMO Silver Standard',   'HMO',  1500, 6500, 'Silver'),
(3, 'HMO-GOLD',     'HMO Gold Plus',         'HMO',   750, 4000, 'Gold'),
(4, 'PPO-BRONZE',   'PPO Bronze Basic',      'PPO',  3000, 9000, 'Bronze'),
(5, 'PPO-SILVER',   'PPO Silver Standard',   'PPO',  1750, 7000, 'Silver'),
(6, 'PPO-GOLD',     'PPO Gold Plus',         'PPO',   900, 4500, 'Gold'),
(7, 'EPO-STANDARD', 'EPO Standard Network',  'EPO',  1250, 6000, 'Silver'),
(8, 'HDHP-HSA',     'HDHP HSA Eligible',     'HDHP', 5000, 9500, 'Bronze');


/* ----------------------------------------------------------------------------
   SOURCE: diagnosis_codes
   Required volume: 12,000 rows
   ---------------------------------------------------------------------------- */

CREATE UNLOGGED TABLE med_src.diagnosis_codes (
    diagnosis_code         VARCHAR(10) PRIMARY KEY,
    diagnosis_description  VARCHAR(200) NOT NULL,
    diagnosis_category     VARCHAR(100) NOT NULL,
    diagnosis_group        VARCHAR(100) NOT NULL
);

INSERT INTO med_src.diagnosis_codes
SELECT
    'D' || LPAD(g::TEXT, 5, '0') AS diagnosis_code,
    'Synthetic ICD-10 diagnosis ' || g AS diagnosis_description,
    CASE
        WHEN g % 10 = 0 THEN 'Cardiovascular'
        WHEN g % 10 = 1 THEN 'Respiratory'
        WHEN g % 10 = 2 THEN 'Musculoskeletal'
        WHEN g % 10 = 3 THEN 'Digestive'
        WHEN g % 10 = 4 THEN 'Endocrine'
        WHEN g % 10 = 5 THEN 'Neurological'
        WHEN g % 10 = 6 THEN 'Infectious Disease'
        WHEN g % 10 = 7 THEN 'Preventive Care'
        WHEN g % 10 = 8 THEN 'Behavioral Health'
        ELSE 'Oncology'
    END AS diagnosis_category,
    CASE
        WHEN g % 3 = 0 THEN 'Acute'
        WHEN g % 3 = 1 THEN 'Chronic'
        ELSE 'Routine'
    END AS diagnosis_group
FROM GENERATE_SERIES(1, 12000) AS g;


/* ----------------------------------------------------------------------------
   SOURCE: procedure_codes
   Required volume: 8,500 rows
   ---------------------------------------------------------------------------- */

CREATE UNLOGGED TABLE med_src.procedure_codes (
    procedure_code         VARCHAR(10) PRIMARY KEY,
    procedure_description  VARCHAR(200) NOT NULL,
    procedure_category     VARCHAR(100) NOT NULL,
    procedure_group        VARCHAR(100) NOT NULL
);

INSERT INTO med_src.procedure_codes
SELECT
    'P' || LPAD(g::TEXT, 5, '0') AS procedure_code,
    'Synthetic CPT procedure ' || g AS procedure_description,
    CASE
        WHEN g % 9 = 0 THEN 'Evaluation and Management'
        WHEN g % 9 = 1 THEN 'Surgery'
        WHEN g % 9 = 2 THEN 'Radiology'
        WHEN g % 9 = 3 THEN 'Laboratory'
        WHEN g % 9 = 4 THEN 'Physical Therapy'
        WHEN g % 9 = 5 THEN 'Emergency Care'
        WHEN g % 9 = 6 THEN 'Preventive Service'
        WHEN g % 9 = 7 THEN 'Anesthesia'
        ELSE 'Durable Medical Equipment'
    END AS procedure_category,
    CASE
        WHEN g % 4 = 0 THEN 'Professional'
        WHEN g % 4 = 1 THEN 'Facility'
        WHEN g % 4 = 2 THEN 'Ancillary'
        ELSE 'Outpatient'
    END AS procedure_group
FROM GENERATE_SERIES(1, 8500) AS g;


/* ----------------------------------------------------------------------------
   SOURCE: members
   Required volume: 500,000 rows
   ---------------------------------------------------------------------------- */

CREATE UNLOGGED TABLE med_src.members (
    member_id          INT PRIMARY KEY,
    first_name         VARCHAR(80) NOT NULL,
    last_name          VARCHAR(80) NOT NULL,
    gender             CHAR(1) NOT NULL,
    date_of_birth      DATE NOT NULL,
    state              CHAR(2) NOT NULL,
    zip_code           VARCHAR(10) NOT NULL,
    plan_id            INT NOT NULL,
    enrollment_date    DATE NOT NULL,
    termination_date   DATE,
    updated_at         TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO med_src.members
SELECT
    g AS member_id,
    'MemberFirst' || g AS first_name,
    'MemberLast' || g AS last_name,
    CASE WHEN g % 2 = 0 THEN 'F' ELSE 'M' END AS gender,
    DATE '1945-01-01' + ((g % 25000) * INTERVAL '1 day') AS date_of_birth,
    CASE
        WHEN g % 10 = 0 THEN 'CA'
        WHEN g % 10 = 1 THEN 'TX'
        WHEN g % 10 = 2 THEN 'NY'
        WHEN g % 10 = 3 THEN 'FL'
        WHEN g % 10 = 4 THEN 'GA'
        WHEN g % 10 = 5 THEN 'IL'
        WHEN g % 10 = 6 THEN 'AZ'
        WHEN g % 10 = 7 THEN 'OH'
        WHEN g % 10 = 8 THEN 'NC'
        ELSE 'PA'
    END AS state,
    LPAD(((10000 + g) % 99999)::TEXT, 5, '0') AS zip_code,
    ((g - 1) % 8) + 1 AS plan_id,
    DATE '2020-01-01' + ((g % 1095) * INTERVAL '1 day') AS enrollment_date,
    NULL::DATE AS termination_date,
    TIMESTAMP '2025-01-01 00:00:00' + ((g % 365) * INTERVAL '1 day') AS updated_at
FROM GENERATE_SERIES(1, 500000) AS g;


/* ----------------------------------------------------------------------------
   SOURCE: member_plan_history
   Required volume: 750,000 rows

   Logic:
   - 250,000 historical rows
   - 500,000 current rows
   Total = 750,000
   ---------------------------------------------------------------------------- */

CREATE UNLOGGED TABLE med_src.member_plan_history (
    member_plan_history_id  BIGSERIAL PRIMARY KEY,
    member_id               INT NOT NULL,
    plan_id                 INT NOT NULL,
    state                   CHAR(2) NOT NULL,
    zip_code                VARCHAR(10) NOT NULL,
    effective_start         DATE NOT NULL,
    effective_end           DATE NOT NULL DEFAULT '9999-12-31',
    source_updated_at       TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO med_src.member_plan_history (
    member_id,
    plan_id,
    state,
    zip_code,
    effective_start,
    effective_end,
    source_updated_at
)
SELECT
    m.member_id,
    ((m.plan_id % 8) + 1) AS old_plan_id,
    m.state,
    LPAD(((20000 + m.member_id) % 99999)::TEXT, 5, '0') AS old_zip_code,
    m.enrollment_date,
    DATE '2023-12-31',
    TIMESTAMP '2023-12-31 23:00:00'
FROM med_src.members m
WHERE m.member_id <= 250000;

INSERT INTO med_src.member_plan_history (
    member_id,
    plan_id,
    state,
    zip_code,
    effective_start,
    effective_end,
    source_updated_at
)
SELECT
    m.member_id,
    m.plan_id,
    m.state,
    m.zip_code,
    CASE
        WHEN m.member_id <= 250000 THEN DATE '2024-01-01'
        ELSE m.enrollment_date
    END AS effective_start,
    DATE '9999-12-31',
    m.updated_at
FROM med_src.members m;


/* ----------------------------------------------------------------------------
   SOURCE: providers
   Required volume: 15,000 rows
   ---------------------------------------------------------------------------- */

CREATE UNLOGGED TABLE med_src.providers (
    provider_id       INT PRIMARY KEY,
    provider_name     VARCHAR(150) NOT NULL,
    provider_type     VARCHAR(50) NOT NULL,
    specialty         VARCHAR(100) NOT NULL,
    npi_number        VARCHAR(20) NOT NULL,
    state             CHAR(2) NOT NULL,
    network_status    VARCHAR(30) NOT NULL,
    updated_at        TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO med_src.providers
SELECT
    g AS provider_id,
    'Provider ' || g AS provider_name,
    CASE
        WHEN g % 5 = 0 THEN 'Hospital'
        WHEN g % 5 = 1 THEN 'Physician'
        WHEN g % 5 = 2 THEN 'Clinic'
        WHEN g % 5 = 3 THEN 'Lab'
        ELSE 'Facility'
    END AS provider_type,
    CASE
        WHEN g % 10 = 0 THEN 'Cardiology'
        WHEN g % 10 = 1 THEN 'Primary Care'
        WHEN g % 10 = 2 THEN 'Orthopedics'
        WHEN g % 10 = 3 THEN 'Radiology'
        WHEN g % 10 = 4 THEN 'Emergency Medicine'
        WHEN g % 10 = 5 THEN 'Pediatrics'
        WHEN g % 10 = 6 THEN 'Dermatology'
        WHEN g % 10 = 7 THEN 'Neurology'
        WHEN g % 10 = 8 THEN 'Oncology'
        ELSE 'Behavioral Health'
    END AS specialty,
    'NPI' || LPAD(g::TEXT, 10, '0') AS npi_number,
    CASE
        WHEN g % 8 = 0 THEN 'CA'
        WHEN g % 8 = 1 THEN 'TX'
        WHEN g % 8 = 2 THEN 'NY'
        WHEN g % 8 = 3 THEN 'FL'
        WHEN g % 8 = 4 THEN 'GA'
        WHEN g % 8 = 5 THEN 'IL'
        WHEN g % 8 = 6 THEN 'AZ'
        ELSE 'OH'
    END AS state,
    CASE WHEN g % 4 = 0 THEN 'OUT_OF_NETWORK' ELSE 'IN_NETWORK' END AS network_status,
    TIMESTAMP '2025-01-01 00:00:00' + ((g % 300) * INTERVAL '1 day') AS updated_at
FROM GENERATE_SERIES(1, 15000) AS g;


/* ----------------------------------------------------------------------------
   SOURCE: provider_network_history
   Required volume: 22,000 rows

   Logic:
   - 7,000 historical rows
   - 15,000 current rows
   Total = 22,000
   ---------------------------------------------------------------------------- */

CREATE UNLOGGED TABLE med_src.provider_network_history (
    provider_network_history_id BIGSERIAL PRIMARY KEY,
    provider_id                 INT NOT NULL,
    network_status              VARCHAR(30) NOT NULL,
    specialty                   VARCHAR(100) NOT NULL,
    effective_start             DATE NOT NULL,
    effective_end               DATE NOT NULL DEFAULT '9999-12-31',
    source_updated_at           TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO med_src.provider_network_history (
    provider_id,
    network_status,
    specialty,
    effective_start,
    effective_end,
    source_updated_at
)
SELECT
    p.provider_id,
    CASE WHEN p.network_status = 'IN_NETWORK' THEN 'OUT_OF_NETWORK' ELSE 'IN_NETWORK' END,
    CASE WHEN p.specialty = 'Primary Care' THEN 'Internal Medicine' ELSE p.specialty END,
    DATE '2020-01-01',
    DATE '2023-12-31',
    TIMESTAMP '2023-12-31 23:00:00'
FROM med_src.providers p
WHERE p.provider_id <= 7000;

INSERT INTO med_src.provider_network_history (
    provider_id,
    network_status,
    specialty,
    effective_start,
    effective_end,
    source_updated_at
)
SELECT
    p.provider_id,
    p.network_status,
    p.specialty,
    CASE
        WHEN p.provider_id <= 7000 THEN DATE '2024-01-01'
        ELSE DATE '2020-01-01'
    END,
    DATE '9999-12-31',
    p.updated_at
FROM med_src.providers p;


/* ----------------------------------------------------------------------------
   SOURCE: claims
   Required volume: 2,000,000 rows
   ---------------------------------------------------------------------------- */

CREATE UNLOGGED TABLE med_src.claims (
    claim_id                     BIGINT PRIMARY KEY,
    member_id                    INT NOT NULL,
    provider_id                  INT NOT NULL,
    primary_diagnosis_code       VARCHAR(10),
    claim_type                   VARCHAR(30) NOT NULL,
    claim_status                 VARCHAR(30) NOT NULL,
    denial_reason                VARCHAR(100),
    service_date                 DATE NOT NULL,
    received_date                DATE NOT NULL,
    processed_date               DATE NOT NULL,
    total_billed                 NUMERIC(12,2) NOT NULL,
    total_allowed                NUMERIC(12,2) NOT NULL,
    total_paid                   NUMERIC(12,2) NOT NULL,
    total_member_responsibility  NUMERIC(12,2) NOT NULL,
    updated_at                   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO med_src.claims
SELECT
    g::BIGINT AS claim_id,
    ((g - 1) % 500000) + 1 AS member_id,
    ((g - 1) % 15000) + 1 AS provider_id,
    'D' || LPAD((((g - 1) % 12000) + 1)::TEXT, 5, '0') AS primary_diagnosis_code,
    CASE
        WHEN g % 5 = 0 THEN 'INPATIENT'
        WHEN g % 5 = 1 THEN 'OUTPATIENT'
        WHEN g % 5 = 2 THEN 'PROFESSIONAL'
        WHEN g % 5 = 3 THEN 'EMERGENCY'
        ELSE 'LAB'
    END AS claim_type,
    CASE
        WHEN g % 13 = 0 THEN 'DENIED'
        WHEN g % 17 = 0 THEN 'PENDED'
        ELSE 'PAID'
    END AS claim_status,
    CASE
        WHEN g % 13 = 0 THEN
            CASE
                WHEN g % 3 = 0 THEN 'Eligibility issue'
                WHEN g % 3 = 1 THEN 'Prior authorization missing'
                ELSE 'Duplicate claim'
            END
        ELSE NULL
    END AS denial_reason,
    DATE '2023-01-01' + ((g % 1000) * INTERVAL '1 day') AS service_date,
    DATE '2023-01-01' + ((g % 1000) * INTERVAL '1 day') + INTERVAL '5 days' AS received_date,
    DATE '2023-01-01' + ((g % 1000) * INTERVAL '1 day') + INTERVAL '20 days' AS processed_date,
    (100 + (g % 900))::NUMERIC(12,2) AS total_billed,
    (80 + (g % 700))::NUMERIC(12,2) AS total_allowed,
    CASE
        WHEN g % 13 = 0 THEN 0
        ELSE LEAST((60 + (g % 600))::NUMERIC(12,2), (80 + (g % 700))::NUMERIC(12,2))
    END AS total_paid,
    CASE
        WHEN g % 13 = 0 THEN 0
        ELSE (20 + (g % 120))::NUMERIC(12,2)
    END AS total_member_responsibility,
    TIMESTAMP '2025-01-01 00:00:00' + ((g % 365) * INTERVAL '1 day') AS updated_at
FROM GENERATE_SERIES(1, 2000000) AS g;


/* ----------------------------------------------------------------------------
   SOURCE: claim_lines
   Required volume: 7,500,000 rows

   Logic:
   - First 1,500,000 claims have 4 lines = 6,000,000
   - Remaining 500,000 claims have 3 lines = 1,500,000
   - Total = 7,500,000
   ---------------------------------------------------------------------------- */

CREATE UNLOGGED TABLE med_src.claim_lines (
    claim_line_id        BIGSERIAL PRIMARY KEY,
    claim_id             BIGINT NOT NULL,
    claim_line_number    INT NOT NULL,
    procedure_code       VARCHAR(10),
    diagnosis_code       VARCHAR(10),
    service_units        INT NOT NULL,
    billed_amount        NUMERIC(12,2) NOT NULL,
    allowed_amount       NUMERIC(12,2) NOT NULL,
    paid_amount          NUMERIC(12,2) NOT NULL,
    UNIQUE (claim_id, claim_line_number)
);

INSERT INTO med_src.claim_lines (
    claim_id,
    claim_line_number,
    procedure_code,
    diagnosis_code,
    service_units,
    billed_amount,
    allowed_amount,
    paid_amount
)
SELECT
    c.claim_id,
    ln AS claim_line_number,
    'P' || LPAD(((((c.claim_id + ln) - 1) % 8500) + 1)::TEXT, 5, '0') AS procedure_code,
    c.primary_diagnosis_code AS diagnosis_code,
    ((c.claim_id + ln) % 4) + 1 AS service_units,
    (50 + ((c.claim_id + ln) % 300))::NUMERIC(12,2) AS billed_amount,
    (40 + ((c.claim_id + ln) % 250))::NUMERIC(12,2) AS allowed_amount,
    CASE
        WHEN c.claim_status = 'DENIED' THEN 0
        ELSE LEAST(
            (30 + ((c.claim_id + ln) % 200))::NUMERIC(12,2),
            (40 + ((c.claim_id + ln) % 250))::NUMERIC(12,2)
        )
    END AS paid_amount
FROM med_src.claims c
JOIN LATERAL GENERATE_SERIES(
    1,
    CASE WHEN c.claim_id <= 1500000 THEN 4 ELSE 3 END
) AS ln
    ON TRUE;


/* Source indexes to support ETL joins */
CREATE INDEX idx_src_member_plan_member_date
    ON med_src.member_plan_history(member_id, effective_start, effective_end);

CREATE INDEX idx_src_provider_network_provider_date
    ON med_src.provider_network_history(provider_id, effective_start, effective_end);

CREATE INDEX idx_src_claims_processed_date
    ON med_src.claims(processed_date);

CREATE INDEX idx_src_claims_member_service
    ON med_src.claims(member_id, service_date);

CREATE INDEX idx_src_claims_provider_service
    ON med_src.claims(provider_id, service_date);

CREATE INDEX idx_src_claim_lines_claim_id
    ON med_src.claim_lines(claim_id);

ANALYZE med_src.plan_types;
ANALYZE med_src.diagnosis_codes;
ANALYZE med_src.procedure_codes;
ANALYZE med_src.members;
ANALYZE med_src.member_plan_history;
ANALYZE med_src.providers;
ANALYZE med_src.provider_network_history;
ANALYZE med_src.claims;
ANALYZE med_src.claim_lines;


/* Verify source volumes */
SELECT 'members' AS source_table, COUNT(*) AS actual_count, 500000 AS expected_count FROM med_src.members
UNION ALL
SELECT 'member_plan_history', COUNT(*), 750000 FROM med_src.member_plan_history
UNION ALL
SELECT 'providers', COUNT(*), 15000 FROM med_src.providers
UNION ALL
SELECT 'provider_network_history', COUNT(*), 22000 FROM med_src.provider_network_history
UNION ALL
SELECT 'claims', COUNT(*), 2000000 FROM med_src.claims
UNION ALL
SELECT 'claim_lines', COUNT(*), 7500000 FROM med_src.claim_lines
UNION ALL
SELECT 'diagnosis_codes', COUNT(*), 12000 FROM med_src.diagnosis_codes
UNION ALL
SELECT 'procedure_codes', COUNT(*), 8500 FROM med_src.procedure_codes
UNION ALL
SELECT 'plan_types', COUNT(*), 8 FROM med_src.plan_types;


/* ============================================================================
   DELIVERABLE 2: PHYSICAL DDL
   ----------------------------------------------------------------------------
   REQUIREMENT:
   Create all dimensions and both fact tables.

   Required dimensions:
   - dim_date
   - dim_member SCD Type 2
   - dim_provider SCD Type 2
   - dim_diagnosis Type 1
   - dim_procedure Type 1
   - dim_plan Type 1

   Required standards:
   - Every dimension has surrogate primary key
   - SCD Type 2 dimensions have effective_start, effective_end, is_current
   - Every fact FK has an index
   - Include Not Applicable placeholder rows for nullable dimension FKs
   ============================================================================ */


CREATE TABLE med_dw.dim_date (
    date_dim_key     SERIAL PRIMARY KEY,
    date_key         INT NOT NULL UNIQUE,
    full_date        DATE NOT NULL UNIQUE,
    day_of_week      SMALLINT NOT NULL,
    day_name         VARCHAR(10) NOT NULL,
    day_of_month     SMALLINT NOT NULL,
    day_of_year      SMALLINT NOT NULL,
    week_of_year     SMALLINT NOT NULL,
    month_number     SMALLINT NOT NULL,
    month_name       VARCHAR(10) NOT NULL,
    quarter_number   SMALLINT NOT NULL,
    year_number      INT NOT NULL,
    year_month       CHAR(7) NOT NULL,
    is_weekend       BOOLEAN NOT NULL
);

CREATE TABLE med_dw.dim_plan (
    plan_key            SERIAL PRIMARY KEY,
    plan_id             INT NOT NULL UNIQUE,
    plan_code           VARCHAR(20) NOT NULL,
    plan_name           VARCHAR(100) NOT NULL,
    plan_type           VARCHAR(20) NOT NULL,
    deductible_amount   NUMERIC(12,2) NOT NULL,
    oop_max_amount      NUMERIC(12,2) NOT NULL,
    metal_tier          VARCHAR(20) NOT NULL
);

CREATE TABLE med_dw.dim_diagnosis (
    diagnosis_key          INT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    diagnosis_code         VARCHAR(10) NOT NULL UNIQUE,
    diagnosis_description  VARCHAR(200) NOT NULL,
    diagnosis_category     VARCHAR(100) NOT NULL,
    diagnosis_group        VARCHAR(100) NOT NULL
);

CREATE TABLE med_dw.dim_procedure (
    procedure_key          INT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    procedure_code         VARCHAR(10) NOT NULL UNIQUE,
    procedure_description  VARCHAR(200) NOT NULL,
    procedure_category     VARCHAR(100) NOT NULL,
    procedure_group        VARCHAR(100) NOT NULL
);

CREATE TABLE med_dw.dim_member (
    member_key        BIGSERIAL PRIMARY KEY,
    member_id         INT NOT NULL,
    first_name        VARCHAR(80) NOT NULL,
    last_name         VARCHAR(80) NOT NULL,
    gender            CHAR(1) NOT NULL,
    date_of_birth     DATE NOT NULL,
    plan_id           INT NOT NULL,
    plan_key          INT NOT NULL REFERENCES med_dw.dim_plan(plan_key),
    state             CHAR(2) NOT NULL,
    zip_code          VARCHAR(10) NOT NULL,
    enrollment_date   DATE NOT NULL,
    termination_date  DATE,
    effective_start   DATE NOT NULL,
    effective_end     DATE NOT NULL DEFAULT '9999-12-31',
    is_current        BOOLEAN NOT NULL DEFAULT TRUE,
    source_updated_at TIMESTAMP
);

CREATE INDEX idx_dim_member_current
    ON med_dw.dim_member(member_id, is_current);

CREATE INDEX idx_dim_member_daterange
    ON med_dw.dim_member(member_id, effective_start, effective_end);

CREATE TABLE med_dw.dim_provider (
    provider_key              BIGSERIAL PRIMARY KEY,
    provider_id               INT NOT NULL,
    provider_name             VARCHAR(150) NOT NULL,
    provider_type             VARCHAR(50) NOT NULL,
    specialty                 VARCHAR(100) NOT NULL,
    npi_number                VARCHAR(20) NOT NULL,
    state                     CHAR(2) NOT NULL,
    network_status            VARCHAR(30) NOT NULL,
    network_effective_date    DATE NOT NULL,
    effective_start           DATE NOT NULL,
    effective_end             DATE NOT NULL DEFAULT '9999-12-31',
    is_current                BOOLEAN NOT NULL DEFAULT TRUE,
    source_updated_at         TIMESTAMP
);

CREATE INDEX idx_dim_provider_current
    ON med_dw.dim_provider(provider_id, is_current);

CREATE INDEX idx_dim_provider_daterange
    ON med_dw.dim_provider(provider_id, effective_start, effective_end);

CREATE TABLE med_dw.etl_dead_letter_claim (
    dead_letter_id   BIGSERIAL PRIMARY KEY,
    claim_id         BIGINT NOT NULL,
    member_id        INT,
    provider_id      INT,
    service_date     DATE,
    reason           VARCHAR(200) NOT NULL,
    logged_at        TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE med_dw.fact_claim (
    claim_key                    BIGSERIAL PRIMARY KEY,
    service_date_key             INT NOT NULL REFERENCES med_dw.dim_date(date_key),
    received_date_key            INT NOT NULL REFERENCES med_dw.dim_date(date_key),
    processed_date_key           INT NOT NULL REFERENCES med_dw.dim_date(date_key),
    member_key                   BIGINT NOT NULL REFERENCES med_dw.dim_member(member_key),
    provider_key                 BIGINT NOT NULL REFERENCES med_dw.dim_provider(provider_key),
    diagnosis_key                INT NOT NULL REFERENCES med_dw.dim_diagnosis(diagnosis_key),
    plan_key                     INT NOT NULL REFERENCES med_dw.dim_plan(plan_key),
    claim_id                     BIGINT NOT NULL UNIQUE,
    member_id                    INT NOT NULL,
    provider_id                  INT NOT NULL,
    claim_type                   VARCHAR(30) NOT NULL,
    claim_status                 VARCHAR(30) NOT NULL,
    denial_reason                VARCHAR(100),
    total_billed                 NUMERIC(12,2) NOT NULL,
    total_allowed                NUMERIC(12,2) NOT NULL,
    total_paid                   NUMERIC(12,2) NOT NULL,
    total_member_responsibility  NUMERIC(12,2) NOT NULL,
    processed_date               DATE NOT NULL,
    etl_loaded_at                TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

/* Every fact FK has an index */
CREATE INDEX idx_fact_claim_service_date ON med_dw.fact_claim(service_date_key);
CREATE INDEX idx_fact_claim_received_date ON med_dw.fact_claim(received_date_key);
CREATE INDEX idx_fact_claim_processed_date ON med_dw.fact_claim(processed_date_key);
CREATE INDEX idx_fact_claim_member ON med_dw.fact_claim(member_key);
CREATE INDEX idx_fact_claim_provider ON med_dw.fact_claim(provider_key);
CREATE INDEX idx_fact_claim_diagnosis ON med_dw.fact_claim(diagnosis_key);
CREATE INDEX idx_fact_claim_plan ON med_dw.fact_claim(plan_key);

CREATE INDEX idx_fact_claim_provider_date_paid
    ON med_dw.fact_claim(provider_key, processed_date_key)
    INCLUDE (total_paid, claim_status, total_allowed);

CREATE TABLE med_dw.fact_claim_line (
    claim_line_key       BIGSERIAL PRIMARY KEY,
    claim_key            BIGINT NOT NULL REFERENCES med_dw.fact_claim(claim_key),
    service_date_key     INT NOT NULL REFERENCES med_dw.dim_date(date_key),
    procedure_key        INT NOT NULL REFERENCES med_dw.dim_procedure(procedure_key),
    diagnosis_key        INT NOT NULL REFERENCES med_dw.dim_diagnosis(diagnosis_key),
    claim_id             BIGINT NOT NULL,
    claim_line_number    INT NOT NULL,
    service_units        INT NOT NULL,
    billed_amount        NUMERIC(12,2) NOT NULL,
    allowed_amount       NUMERIC(12,2) NOT NULL,
    paid_amount          NUMERIC(12,2) NOT NULL,
    etl_loaded_at        TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_fact_claim_line UNIQUE (claim_id, claim_line_number)
);

/* Every fact FK has an index */
CREATE INDEX idx_fact_claim_line_claim ON med_dw.fact_claim_line(claim_key);
CREATE INDEX idx_fact_claim_line_service_date ON med_dw.fact_claim_line(service_date_key);
CREATE INDEX idx_fact_claim_line_procedure ON med_dw.fact_claim_line(procedure_key);
CREATE INDEX idx_fact_claim_line_diagnosis ON med_dw.fact_claim_line(diagnosis_key);
CREATE INDEX idx_fact_claim_line_claim_id ON med_dw.fact_claim_line(claim_id);


/* ============================================================================
   DELIVERABLE 3: ETL SQL
   ----------------------------------------------------------------------------
   REQUIREMENT:
   Populate all dimensions and both fact tables.

   Covered:
   - dim_date using GENERATE_SERIES for 2020-2030
   - dim_member SCD Type 2 close-then-insert pattern
   - dim_provider SCD Type 2 close-then-insert pattern
   - dim_diagnosis and dim_procedure Type 1 UPSERT
   - fact_claim incremental load using processed_date high-water mark
   - dead-letter handling for missing dimension lookups
   - fact_claim_line loads after fact_claim
   ============================================================================ */


/* Load dim_date */
INSERT INTO med_dw.dim_date (
    date_key,
    full_date,
    day_of_week,
    day_name,
    day_of_month,
    day_of_year,
    week_of_year,
    month_number,
    month_name,
    quarter_number,
    year_number,
    year_month,
    is_weekend
)
SELECT
    TO_CHAR(d, 'YYYYMMDD')::INT,
    d::DATE,
    EXTRACT(ISODOW FROM d)::SMALLINT,
    TRIM(TO_CHAR(d, 'Day')),
    EXTRACT(DAY FROM d)::SMALLINT,
    EXTRACT(DOY FROM d)::SMALLINT,
    EXTRACT(WEEK FROM d)::SMALLINT,
    EXTRACT(MONTH FROM d)::SMALLINT,
    TRIM(TO_CHAR(d, 'Month')),
    EXTRACT(QUARTER FROM d)::SMALLINT,
    EXTRACT(YEAR FROM d)::INT,
    TO_CHAR(d, 'YYYY-MM'),
    EXTRACT(ISODOW FROM d) IN (6, 7)
FROM GENERATE_SERIES(
    '2020-01-01'::DATE,
    '2030-12-31'::DATE,
    '1 day'::INTERVAL
) AS d
ON CONFLICT (date_key) DO NOTHING;


/* Load dim_plan as Type 1 */
INSERT INTO med_dw.dim_plan (
    plan_id,
    plan_code,
    plan_name,
    plan_type,
    deductible_amount,
    oop_max_amount,
    metal_tier
)
SELECT
    plan_id,
    plan_code,
    plan_name,
    plan_type,
    deductible_amount,
    oop_max_amount,
    metal_tier
FROM med_src.plan_types
ON CONFLICT (plan_id) DO UPDATE SET
    plan_code = EXCLUDED.plan_code,
    plan_name = EXCLUDED.plan_name,
    plan_type = EXCLUDED.plan_type,
    deductible_amount = EXCLUDED.deductible_amount,
    oop_max_amount = EXCLUDED.oop_max_amount,
    metal_tier = EXCLUDED.metal_tier;


/* Load dim_diagnosis as Type 1 with Not Applicable row */
INSERT INTO med_dw.dim_diagnosis (
    diagnosis_key,
    diagnosis_code,
    diagnosis_description,
    diagnosis_category,
    diagnosis_group
)
VALUES (-1, 'N/A', 'Not Applicable', 'Not Applicable', 'Not Applicable')
ON CONFLICT (diagnosis_code) DO NOTHING;

INSERT INTO med_dw.dim_diagnosis (
    diagnosis_code,
    diagnosis_description,
    diagnosis_category,
    diagnosis_group
)
SELECT
    diagnosis_code,
    diagnosis_description,
    diagnosis_category,
    diagnosis_group
FROM med_src.diagnosis_codes
ON CONFLICT (diagnosis_code) DO UPDATE SET
    diagnosis_description = EXCLUDED.diagnosis_description,
    diagnosis_category = EXCLUDED.diagnosis_category,
    diagnosis_group = EXCLUDED.diagnosis_group;


/* Load dim_procedure as Type 1 with Not Applicable row */
INSERT INTO med_dw.dim_procedure (
    procedure_key,
    procedure_code,
    procedure_description,
    procedure_category,
    procedure_group
)
VALUES (-1, 'N/A', 'Not Applicable', 'Not Applicable', 'Not Applicable')
ON CONFLICT (procedure_code) DO NOTHING;

INSERT INTO med_dw.dim_procedure (
    procedure_code,
    procedure_description,
    procedure_category,
    procedure_group
)
SELECT
    procedure_code,
    procedure_description,
    procedure_category,
    procedure_group
FROM med_src.procedure_codes
ON CONFLICT (procedure_code) DO UPDATE SET
    procedure_description = EXCLUDED.procedure_description,
    procedure_category = EXCLUDED.procedure_category,
    procedure_group = EXCLUDED.procedure_group;


/* Initial historical backfill for dim_member from member_plan_history */
INSERT INTO med_dw.dim_member (
    member_id,
    first_name,
    last_name,
    gender,
    date_of_birth,
    plan_id,
    plan_key,
    state,
    zip_code,
    enrollment_date,
    termination_date,
    effective_start,
    effective_end,
    is_current,
    source_updated_at
)
SELECT
    m.member_id,
    m.first_name,
    m.last_name,
    m.gender,
    m.date_of_birth,
    mph.plan_id,
    dp.plan_key,
    mph.state,
    mph.zip_code,
    m.enrollment_date,
    m.termination_date,
    mph.effective_start,
    mph.effective_end,
    mph.effective_end = DATE '9999-12-31',
    mph.source_updated_at
FROM med_src.member_plan_history mph
JOIN med_src.members m
    ON mph.member_id = m.member_id
JOIN med_dw.dim_plan dp
    ON mph.plan_id = dp.plan_id;


/* Required SCD Type 2 close-then-insert pattern for dim_member */
DROP TABLE IF EXISTS stg_member_current;

CREATE TEMPORARY TABLE stg_member_current AS
SELECT
    m.member_id,
    m.first_name,
    m.last_name,
    m.gender,
    m.date_of_birth,
    m.plan_id,
    dp.plan_key,
    m.state,
    m.zip_code,
    m.enrollment_date,
    m.termination_date,
    CURRENT_DATE AS effective_start,
    DATE '9999-12-31' AS effective_end,
    m.updated_at AS source_updated_at
FROM med_src.members m
JOIN med_dw.dim_plan dp
    ON m.plan_id = dp.plan_id;

UPDATE med_dw.dim_member dm
SET
    effective_end = CURRENT_DATE - 1,
    is_current = FALSE
FROM stg_member_current stg
WHERE dm.member_id = stg.member_id
  AND dm.is_current = TRUE
  AND (
       dm.plan_id IS DISTINCT FROM stg.plan_id
    OR dm.state IS DISTINCT FROM stg.state
    OR dm.zip_code IS DISTINCT FROM stg.zip_code
  );

INSERT INTO med_dw.dim_member (
    member_id,
    first_name,
    last_name,
    gender,
    date_of_birth,
    plan_id,
    plan_key,
    state,
    zip_code,
    enrollment_date,
    termination_date,
    effective_start,
    effective_end,
    is_current,
    source_updated_at
)
SELECT
    stg.member_id,
    stg.first_name,
    stg.last_name,
    stg.gender,
    stg.date_of_birth,
    stg.plan_id,
    stg.plan_key,
    stg.state,
    stg.zip_code,
    stg.enrollment_date,
    stg.termination_date,
    stg.effective_start,
    stg.effective_end,
    TRUE,
    stg.source_updated_at
FROM stg_member_current stg
WHERE NOT EXISTS (
    SELECT 1
    FROM med_dw.dim_member dm
    WHERE dm.member_id = stg.member_id
      AND dm.is_current = TRUE
);


/* Verification: should return 0 rows */
SELECT
    member_id,
    COUNT(*) AS current_row_count
FROM med_dw.dim_member
WHERE is_current = TRUE
GROUP BY member_id
HAVING COUNT(*) > 1;


/* Initial historical backfill for dim_provider from provider_network_history */
INSERT INTO med_dw.dim_provider (
    provider_id,
    provider_name,
    provider_type,
    specialty,
    npi_number,
    state,
    network_status,
    network_effective_date,
    effective_start,
    effective_end,
    is_current,
    source_updated_at
)
SELECT
    p.provider_id,
    p.provider_name,
    p.provider_type,
    pnh.specialty,
    p.npi_number,
    p.state,
    pnh.network_status,
    pnh.effective_start,
    pnh.effective_start,
    pnh.effective_end,
    pnh.effective_end = DATE '9999-12-31',
    pnh.source_updated_at
FROM med_src.provider_network_history pnh
JOIN med_src.providers p
    ON pnh.provider_id = p.provider_id;


/* Required SCD Type 2 close-then-insert pattern for dim_provider */
DROP TABLE IF EXISTS stg_provider_current;

CREATE TEMPORARY TABLE stg_provider_current AS
SELECT
    p.provider_id,
    p.provider_name,
    p.provider_type,
    p.specialty,
    p.npi_number,
    p.state,
    p.network_status,
    CURRENT_DATE AS network_effective_date,
    CURRENT_DATE AS effective_start,
    DATE '9999-12-31' AS effective_end,
    p.updated_at AS source_updated_at
FROM med_src.providers p;

UPDATE med_dw.dim_provider dp
SET
    effective_end = CURRENT_DATE - 1,
    is_current = FALSE
FROM stg_provider_current stg
WHERE dp.provider_id = stg.provider_id
  AND dp.is_current = TRUE
  AND (
       dp.network_status IS DISTINCT FROM stg.network_status
    OR dp.specialty IS DISTINCT FROM stg.specialty
  );

INSERT INTO med_dw.dim_provider (
    provider_id,
    provider_name,
    provider_type,
    specialty,
    npi_number,
    state,
    network_status,
    network_effective_date,
    effective_start,
    effective_end,
    is_current,
    source_updated_at
)
SELECT
    stg.provider_id,
    stg.provider_name,
    stg.provider_type,
    stg.specialty,
    stg.npi_number,
    stg.state,
    stg.network_status,
    stg.network_effective_date,
    stg.effective_start,
    stg.effective_end,
    TRUE,
    stg.source_updated_at
FROM stg_provider_current stg
WHERE NOT EXISTS (
    SELECT 1
    FROM med_dw.dim_provider dp
    WHERE dp.provider_id = stg.provider_id
      AND dp.is_current = TRUE
);


/* Verification: should return 0 rows */
SELECT
    provider_id,
    COUNT(*) AS current_row_count
FROM med_dw.dim_provider
WHERE is_current = TRUE
GROUP BY provider_id
HAVING COUNT(*) > 1;

ANALYZE med_dw.dim_date;
ANALYZE med_dw.dim_plan;
ANALYZE med_dw.dim_diagnosis;
ANALYZE med_dw.dim_procedure;
ANALYZE med_dw.dim_member;
ANALYZE med_dw.dim_provider;


/* Load fact_claim with processed_date high-water mark and dead-letter handling */
DO $$
DECLARE
    v_hwm DATE;
BEGIN
    SELECT COALESCE(MAX(processed_date), DATE '1900-01-01')
    INTO v_hwm
    FROM med_dw.fact_claim;

    INSERT INTO med_dw.etl_dead_letter_claim (
        claim_id,
        member_id,
        provider_id,
        service_date,
        reason
    )
    SELECT
        c.claim_id,
        c.member_id,
        c.provider_id,
        c.service_date,
        CASE
            WHEN dm.member_key IS NULL AND dp.provider_key IS NULL
                THEN 'Missing SCD-aware member and provider dimension lookup'
            WHEN dm.member_key IS NULL
                THEN 'Missing SCD-aware member dimension lookup'
            WHEN dp.provider_key IS NULL
                THEN 'Missing SCD-aware provider dimension lookup'
            ELSE 'Unknown lookup issue'
        END AS reason
    FROM med_src.claims c
    LEFT JOIN med_dw.dim_member dm
        ON c.member_id = dm.member_id
       AND c.service_date BETWEEN dm.effective_start AND dm.effective_end
    LEFT JOIN med_dw.dim_provider dp
        ON c.provider_id = dp.provider_id
       AND c.service_date BETWEEN dp.effective_start AND dp.effective_end
    WHERE c.processed_date > v_hwm
      AND (dm.member_key IS NULL OR dp.provider_key IS NULL);

    INSERT INTO med_dw.fact_claim (
        service_date_key,
        received_date_key,
        processed_date_key,
        member_key,
        provider_key,
        diagnosis_key,
        plan_key,
        claim_id,
        member_id,
        provider_id,
        claim_type,
        claim_status,
        denial_reason,
        total_billed,
        total_allowed,
        total_paid,
        total_member_responsibility,
        processed_date
    )
    SELECT
        TO_CHAR(c.service_date, 'YYYYMMDD')::INT,
        TO_CHAR(c.received_date, 'YYYYMMDD')::INT,
        TO_CHAR(c.processed_date, 'YYYYMMDD')::INT,
        dm.member_key,
        dp.provider_key,
        COALESCE(ddx.diagnosis_key, -1),
        dm.plan_key,
        c.claim_id,
        c.member_id,
        c.provider_id,
        c.claim_type,
        c.claim_status,
        c.denial_reason,
        c.total_billed,
        c.total_allowed,
        c.total_paid,
        c.total_member_responsibility,
        c.processed_date
    FROM med_src.claims c
    JOIN med_dw.dim_member dm
        ON c.member_id = dm.member_id
       AND c.service_date BETWEEN dm.effective_start AND dm.effective_end
    JOIN med_dw.dim_provider dp
        ON c.provider_id = dp.provider_id
       AND c.service_date BETWEEN dp.effective_start AND dp.effective_end
    LEFT JOIN med_dw.dim_diagnosis ddx
        ON c.primary_diagnosis_code = ddx.diagnosis_code
    WHERE c.processed_date > v_hwm
    ON CONFLICT (claim_id) DO NOTHING;
END $$;


/* Load fact_claim_line after fact_claim */
INSERT INTO med_dw.fact_claim_line (
    claim_key,
    service_date_key,
    procedure_key,
    diagnosis_key,
    claim_id,
    claim_line_number,
    service_units,
    billed_amount,
    allowed_amount,
    paid_amount
)
SELECT
    fc.claim_key,
    fc.service_date_key,
    COALESCE(dp.procedure_key, -1),
    COALESCE(ddx.diagnosis_key, -1),
    cl.claim_id,
    cl.claim_line_number,
    cl.service_units,
    cl.billed_amount,
    cl.allowed_amount,
    cl.paid_amount
FROM med_src.claim_lines cl
JOIN med_dw.fact_claim fc
    ON cl.claim_id = fc.claim_id
LEFT JOIN med_dw.dim_procedure dp
    ON cl.procedure_code = dp.procedure_code
LEFT JOIN med_dw.dim_diagnosis ddx
    ON cl.diagnosis_code = ddx.diagnosis_code
ON CONFLICT (claim_id, claim_line_number) DO NOTHING;

ANALYZE med_dw.fact_claim;
ANALYZE med_dw.fact_claim_line;


/* Verify warehouse row counts */
SELECT 'dim_date' AS table_name, COUNT(*) AS row_count FROM med_dw.dim_date
UNION ALL
SELECT 'dim_plan', COUNT(*) FROM med_dw.dim_plan
UNION ALL
SELECT 'dim_diagnosis', COUNT(*) FROM med_dw.dim_diagnosis
UNION ALL
SELECT 'dim_procedure', COUNT(*) FROM med_dw.dim_procedure
UNION ALL
SELECT 'dim_member', COUNT(*) FROM med_dw.dim_member
UNION ALL
SELECT 'dim_provider', COUNT(*) FROM med_dw.dim_provider
UNION ALL
SELECT 'fact_claim', COUNT(*) FROM med_dw.fact_claim
UNION ALL
SELECT 'fact_claim_line', COUNT(*) FROM med_dw.fact_claim_line
UNION ALL
SELECT 'etl_dead_letter_claim', COUNT(*) FROM med_dw.etl_dead_letter_claim;


/* ============================================================================
   DELIVERABLE 4: ANALYTICAL QUERIES
   ----------------------------------------------------------------------------
   REQUIREMENT:
   Write 8 analytical queries on the warehouse schema.
   ============================================================================ */


/* ----------------------------------------------------------------------------
   Query 1:
   Top 20 providers by total paid amount, with YoY comparison.

   Business question:
   Which providers received the highest total paid amount, and how does that
   compare year over year?

   Warehouse benefit:
   fact_claim stores payment measures, dim_provider gives provider attributes,
   and dim_date enables year-level comparison.
   ---------------------------------------------------------------------------- */

WITH provider_yearly AS (
    SELECT
        dp.provider_id,
        dp.provider_name,
        dp.specialty,
        dd.year_number,
        SUM(fc.total_paid) AS total_paid
    FROM med_dw.fact_claim fc
    JOIN med_dw.dim_provider dp
        ON fc.provider_key = dp.provider_key
    JOIN med_dw.dim_date dd
        ON fc.processed_date_key = dd.date_key
    GROUP BY
        dp.provider_id,
        dp.provider_name,
        dp.specialty,
        dd.year_number
),
with_lag AS (
    SELECT
        provider_id,
        provider_name,
        specialty,
        year_number,
        total_paid,
        LAG(total_paid) OVER (
            PARTITION BY provider_id
            ORDER BY year_number
        ) AS prior_year_paid
    FROM provider_yearly
)
SELECT
    provider_id,
    provider_name,
    specialty,
    year_number,
    total_paid,
    prior_year_paid,
    ROUND(
        (total_paid - COALESCE(prior_year_paid, 0))
        / NULLIF(prior_year_paid, 0) * 100,
        2
    ) AS yoy_growth_pct
FROM with_lag
WHERE year_number = 2025
ORDER BY total_paid DESC
LIMIT 20;


/* ----------------------------------------------------------------------------
   Query 2:
   Claims paid by ICD-10 diagnosis category, ranked by spend.

   Business question:
   What diagnosis categories cost the most?

   Warehouse benefit:
   fact_claim links paid amounts to dim_diagnosis categories.
   ---------------------------------------------------------------------------- */

SELECT
    dx.diagnosis_category,
    COUNT(*) AS claim_count,
    SUM(fc.total_paid) AS total_paid,
    RANK() OVER (
        ORDER BY SUM(fc.total_paid) DESC
    ) AS spend_rank
FROM med_dw.fact_claim fc
JOIN med_dw.dim_diagnosis dx
    ON fc.diagnosis_key = dx.diagnosis_key
GROUP BY dx.diagnosis_category
ORDER BY spend_rank;


/* ----------------------------------------------------------------------------
   Query 3:
   Member utilization rate by plan type and month.

   Business question:
   How many claims occur per 1,000 active claiming members by plan type/month?

   Warehouse benefit:
   fact_claim provides utilization events, dim_member links members, dim_plan
   gives plan type, and dim_date provides month.
   ---------------------------------------------------------------------------- */

WITH claim_activity AS (
    SELECT
        dp.plan_type,
        dd.year_month,
        COUNT(fc.claim_key) AS claim_count,
        COUNT(DISTINCT fc.member_key) AS active_members
    FROM med_dw.fact_claim fc
    JOIN med_dw.dim_member dm
        ON fc.member_key = dm.member_key
    JOIN med_dw.dim_plan dp
        ON dm.plan_key = dp.plan_key
    JOIN med_dw.dim_date dd
        ON fc.service_date_key = dd.date_key
    GROUP BY
        dp.plan_type,
        dd.year_month
)
SELECT
    plan_type,
    year_month,
    claim_count,
    active_members,
    ROUND(claim_count * 1000.0 / NULLIF(active_members, 0), 2) AS claims_per_1000_members,
    SUM(active_members) OVER (
        PARTITION BY year_month
    ) AS total_active_members_in_month
FROM claim_activity
ORDER BY year_month, plan_type;


/* ----------------------------------------------------------------------------
   Query 4:
   Denied claims analysis by provider specialty and claim type.

   Business question:
   Which provider specialties and claim types have high denial rates?

   Warehouse benefit:
   fact_claim stores status/type, dim_provider stores specialty.
   ---------------------------------------------------------------------------- */

SELECT
    dp.specialty,
    fc.claim_type,
    COUNT(*) AS total_claims,
    SUM(CASE WHEN fc.claim_status = 'DENIED' THEN 1 ELSE 0 END) AS denied_claims,
    ROUND(
        SUM(CASE WHEN fc.claim_status = 'DENIED' THEN 1 ELSE 0 END) * 100.0
        / COUNT(*),
        2
    ) AS denial_rate_pct
FROM med_dw.fact_claim fc
JOIN med_dw.dim_provider dp
    ON fc.provider_key = dp.provider_key
GROUP BY
    dp.specialty,
    fc.claim_type
ORDER BY denial_rate_pct DESC;


/* ----------------------------------------------------------------------------
   Query 5:
   Out-of-network cost comparison.

   Business question:
   How much is paid per member per year for in-network vs out-of-network care?

   Warehouse benefit:
   dim_provider preserves network status historically through SCD Type 2.
   ---------------------------------------------------------------------------- */

SELECT
    dd.year_number,
    SUM(CASE WHEN dp.network_status = 'IN_NETWORK' THEN fc.total_paid ELSE 0 END) AS in_network_paid,
    SUM(CASE WHEN dp.network_status = 'OUT_OF_NETWORK' THEN fc.total_paid ELSE 0 END) AS out_of_network_paid,
    COUNT(DISTINCT fc.member_key) AS members_with_claims,
    ROUND(
        SUM(CASE WHEN dp.network_status = 'IN_NETWORK' THEN fc.total_paid ELSE 0 END)
        / NULLIF(COUNT(DISTINCT fc.member_key), 0),
        2
    ) AS in_network_paid_per_member,
    ROUND(
        SUM(CASE WHEN dp.network_status = 'OUT_OF_NETWORK' THEN fc.total_paid ELSE 0 END)
        / NULLIF(COUNT(DISTINCT fc.member_key), 0),
        2
    ) AS out_of_network_paid_per_member
FROM med_dw.fact_claim fc
JOIN med_dw.dim_provider dp
    ON fc.provider_key = dp.provider_key
JOIN med_dw.dim_date dd
    ON fc.service_date_key = dd.date_key
GROUP BY dd.year_number
ORDER BY dd.year_number;


/* ----------------------------------------------------------------------------
   Query 6:
   Monthly claims volume trend with 3-month moving average.

   Business question:
   How is claims volume trending over time?

   Warehouse benefit:
   fact_claim stores claim activity and dim_date gives reporting month.
   ---------------------------------------------------------------------------- */

WITH monthly_claims AS (
    SELECT
        dd.year_month,
        MIN(dd.full_date) AS month_start_date,
        COUNT(*) AS claim_count,
        SUM(fc.total_paid) AS total_paid
    FROM med_dw.fact_claim fc
    JOIN med_dw.dim_date dd
        ON fc.processed_date_key = dd.date_key
    GROUP BY dd.year_month
)
SELECT
    year_month,
    claim_count,
    total_paid,
    ROUND(
        AVG(claim_count) OVER (
            ORDER BY month_start_date
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ),
        2
    ) AS moving_3_month_avg_claims
FROM monthly_claims
ORDER BY month_start_date;


/* ----------------------------------------------------------------------------
   Query 7:
   Member cohort analysis.

   Business question:
   For each enrollment year, how frequently do members submit claims during
   their first 12 months?

   Warehouse benefit:
   dim_member stores enrollment dates and fact_claim stores claims.
   ---------------------------------------------------------------------------- */

WITH current_members AS (
    SELECT
        member_key,
        member_id,
        enrollment_date,
        EXTRACT(YEAR FROM enrollment_date)::INT AS enrollment_year
    FROM med_dw.dim_member
    WHERE is_current = TRUE
),
claims_first_12 AS (
    SELECT
        cm.enrollment_year,
        cm.member_key,
        fc.claim_key
    FROM current_members cm
    LEFT JOIN med_dw.fact_claim fc
        ON cm.member_key = fc.member_key
    LEFT JOIN med_dw.dim_date dd
        ON fc.service_date_key = dd.date_key
    WHERE dd.full_date >= cm.enrollment_date
      AND dd.full_date < cm.enrollment_date + INTERVAL '12 months'
),
cohort_summary AS (
    SELECT
        enrollment_year,
        COUNT(DISTINCT member_key) AS members_with_claims,
        COUNT(claim_key) AS claims_in_first_12_months
    FROM claims_first_12
    GROUP BY enrollment_year
)
SELECT
    enrollment_year,
    members_with_claims,
    claims_in_first_12_months,
    ROUND(
        claims_in_first_12_months * 1.0
        / NULLIF(members_with_claims, 0),
        2
    ) AS claims_per_member_first_12_months,
    RANK() OVER (
        ORDER BY claims_in_first_12_months DESC
    ) AS cohort_frequency_rank
FROM cohort_summary
ORDER BY enrollment_year;


/* ----------------------------------------------------------------------------
   Query 8:
   Running cumulative paid amount by provider YTD, flagging when provider crosses
   $1M.

   Business question:
   When does each provider cross $1M in cumulative paid amount?

   Warehouse benefit:
   fact_claim stores paid amounts and dim_date supports YTD ordering.
   ---------------------------------------------------------------------------- */

WITH provider_daily AS (
    SELECT
        dp.provider_id,
        dp.provider_name,
        dd.year_number,
        dd.full_date,
        SUM(fc.total_paid) AS daily_paid
    FROM med_dw.fact_claim fc
    JOIN med_dw.dim_provider dp
        ON fc.provider_key = dp.provider_key
    JOIN med_dw.dim_date dd
        ON fc.processed_date_key = dd.date_key
    GROUP BY
        dp.provider_id,
        dp.provider_name,
        dd.year_number,
        dd.full_date
),
running AS (
    SELECT
        provider_id,
        provider_name,
        year_number,
        full_date,
        daily_paid,
        SUM(daily_paid) OVER (
            PARTITION BY provider_id, year_number
            ORDER BY full_date
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS cumulative_paid_ytd
    FROM provider_daily
)
SELECT
    provider_id,
    provider_name,
    year_number,
    full_date,
    daily_paid,
    cumulative_paid_ytd,
    cumulative_paid_ytd >= 1000000 AS crossed_1m_flag
FROM running
WHERE year_number = 2025
ORDER BY provider_id, full_date;


/* ============================================================================
   DELIVERABLE 5: PERFORMANCE OPTIMIZATION
   ----------------------------------------------------------------------------
   REQUIREMENT:
   Provide optimization report:
   - Index strategy
   - EXPLAIN ANALYZE on queries #1 and #6
   - Materialized view for monthly claims summary
   - EXPLAIN before and after materialized view
   ============================================================================ */


/* ----------------------------------------------------------------------------
   INDEX STRATEGY REPORT:

   fact_claim indexes:
   - idx_fact_claim_service_date: B-tree on service_date_key
     Supports service-date filtering and utilization analysis.

   - idx_fact_claim_received_date: B-tree on received_date_key
     Supports claims intake/aging analysis.

   - idx_fact_claim_processed_date: B-tree on processed_date_key
     Supports monthly processed claims trend and query #6.

   - idx_fact_claim_member: B-tree on member_key
     Supports member utilization and cohort analysis.

   - idx_fact_claim_provider: B-tree on provider_key
     Supports provider performance reporting.

   - idx_fact_claim_diagnosis: B-tree on diagnosis_key
     Supports diagnosis category spend analysis.

   - idx_fact_claim_plan: B-tree on plan_key
     Supports plan utilization analysis.

   - idx_fact_claim_provider_date_paid:
     Covering B-tree on provider_key and processed_date_key including total_paid.
     Supports top provider and provider performance reporting.

   fact_claim_line indexes:
   - idx_fact_claim_line_claim: B-tree on claim_key
     Supports joining line facts to claim header.

   - idx_fact_claim_line_service_date: B-tree on service_date_key
     Supports service-date analysis at line grain.

   - idx_fact_claim_line_procedure: B-tree on procedure_key
     Supports procedure utilization analysis.

   - idx_fact_claim_line_diagnosis: B-tree on diagnosis_key
     Supports diagnosis line-level analysis.

   - idx_fact_claim_line_claim_id: B-tree on claim_id
     Supports claim drill-through and header lookup.

   Index intentionally not created:
   A standalone index on total_paid was not created. Most analytical queries
   filter/group by provider/date/diagnosis first. Indexing total_paid alone
   would add write overhead with limited benefit.
   ---------------------------------------------------------------------------- */

ANALYZE med_dw.fact_claim;
ANALYZE med_dw.fact_claim_line;
ANALYZE med_dw.dim_date;
ANALYZE med_dw.dim_provider;
ANALYZE med_dw.dim_member;
ANALYZE med_dw.dim_diagnosis;
ANALYZE med_dw.dim_procedure;
ANALYZE med_dw.dim_plan;


/* EXPLAIN ANALYZE for Query #1 */
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
WITH provider_yearly AS (
    SELECT
        dp.provider_id,
        dp.provider_name,
        dp.specialty,
        dd.year_number,
        SUM(fc.total_paid) AS total_paid
    FROM med_dw.fact_claim fc
    JOIN med_dw.dim_provider dp
        ON fc.provider_key = dp.provider_key
    JOIN med_dw.dim_date dd
        ON fc.processed_date_key = dd.date_key
    GROUP BY
        dp.provider_id,
        dp.provider_name,
        dp.specialty,
        dd.year_number
),
with_lag AS (
    SELECT
        provider_id,
        provider_name,
        specialty,
        year_number,
        total_paid,
        LAG(total_paid) OVER (
            PARTITION BY provider_id
            ORDER BY year_number
        ) AS prior_year_paid
    FROM provider_yearly
)
SELECT
    provider_id,
    provider_name,
    specialty,
    year_number,
    total_paid,
    prior_year_paid
FROM with_lag
WHERE year_number = 2025
ORDER BY total_paid DESC
LIMIT 20;


/* EXPLAIN ANALYZE for Query #6 before materialized view */
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
WITH monthly_claims AS (
    SELECT
        dd.year_month,
        MIN(dd.full_date) AS month_start_date,
        COUNT(*) AS claim_count,
        SUM(fc.total_paid) AS total_paid
    FROM med_dw.fact_claim fc
    JOIN med_dw.dim_date dd
        ON fc.processed_date_key = dd.date_key
    GROUP BY dd.year_month
)
SELECT
    year_month,
    claim_count,
    total_paid,
    ROUND(
        AVG(claim_count) OVER (
            ORDER BY month_start_date
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ),
        2
    ) AS moving_3_month_avg_claims
FROM monthly_claims
ORDER BY month_start_date;


/* Materialized view for monthly claims summary */
DROP MATERIALIZED VIEW IF EXISTS med_dw.mv_monthly_claims_summary;

CREATE MATERIALIZED VIEW med_dw.mv_monthly_claims_summary AS
SELECT
    dd.year_month,
    MIN(dd.full_date) AS month_start_date,
    COUNT(*) AS claim_count,
    SUM(fc.total_billed) AS total_billed,
    SUM(fc.total_allowed) AS total_allowed,
    SUM(fc.total_paid) AS total_paid,
    SUM(CASE WHEN fc.claim_status = 'DENIED' THEN 1 ELSE 0 END) AS denied_claim_count
FROM med_dw.fact_claim fc
JOIN med_dw.dim_date dd
    ON fc.processed_date_key = dd.date_key
GROUP BY dd.year_month;

CREATE UNIQUE INDEX idx_mv_monthly_claims_summary
    ON med_dw.mv_monthly_claims_summary(year_month);

ANALYZE med_dw.mv_monthly_claims_summary;


/* EXPLAIN ANALYZE for Query #6 after materialized view */
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT
    year_month,
    claim_count,
    total_paid,
    ROUND(
        AVG(claim_count) OVER (
            ORDER BY month_start_date
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ),
        2
    ) AS moving_3_month_avg_claims
FROM med_dw.mv_monthly_claims_summary
ORDER BY month_start_date;


/* Refresh recommendation:
   Refresh med_dw.mv_monthly_claims_summary nightly after the claims ETL load.
   If dashboards need intraday updates, refresh every 2 to 4 hours during the
   business day and once nightly after final claims processing.
*/


/* ============================================================================
   DELIVERABLE 6: DATA QUALITY REPORT
   ----------------------------------------------------------------------------
   REQUIREMENT:
   Run quality checks and produce a report:
   - check name
   - total rows evaluated
   - passed
   - failed
   - pass rate
   - status PASS/FAIL at 99% threshold
   ============================================================================ */

CREATE TABLE med_dw.quality_report (
    check_name       VARCHAR(200),
    total_rows       BIGINT,
    passed           BIGINT,
    failed           BIGINT,
    pass_rate        NUMERIC(8,4),
    status           VARCHAR(10)
);

TRUNCATE TABLE med_dw.quality_report;


/* Check 1: fact_claim valid service_date_key */
INSERT INTO med_dw.quality_report
SELECT
    'fact_claim valid service_date_key',
    COUNT(*),
    COUNT(*) FILTER (WHERE dd.date_key IS NOT NULL),
    COUNT(*) FILTER (WHERE dd.date_key IS NULL),
    ROUND(COUNT(*) FILTER (WHERE dd.date_key IS NOT NULL) * 1.0 / NULLIF(COUNT(*), 0), 4),
    CASE
        WHEN COUNT(*) FILTER (WHERE dd.date_key IS NOT NULL) * 1.0 / NULLIF(COUNT(*), 0) >= 0.99
        THEN 'PASS' ELSE 'FAIL'
    END
FROM med_dw.fact_claim fc
LEFT JOIN med_dw.dim_date dd
    ON fc.service_date_key = dd.date_key;


/* Check 2: fact_claim valid member_key */
INSERT INTO med_dw.quality_report
SELECT
    'fact_claim valid member_key',
    COUNT(*),
    COUNT(*) FILTER (WHERE dm.member_key IS NOT NULL),
    COUNT(*) FILTER (WHERE dm.member_key IS NULL),
    ROUND(COUNT(*) FILTER (WHERE dm.member_key IS NOT NULL) * 1.0 / NULLIF(COUNT(*), 0), 4),
    CASE
        WHEN COUNT(*) FILTER (WHERE dm.member_key IS NOT NULL) * 1.0 / NULLIF(COUNT(*), 0) >= 0.99
        THEN 'PASS' ELSE 'FAIL'
    END
FROM med_dw.fact_claim fc
LEFT JOIN med_dw.dim_member dm
    ON fc.member_key = dm.member_key;


/* Check 3: fact_claim valid provider_key */
INSERT INTO med_dw.quality_report
SELECT
    'fact_claim valid provider_key',
    COUNT(*),
    COUNT(*) FILTER (WHERE dp.provider_key IS NOT NULL),
    COUNT(*) FILTER (WHERE dp.provider_key IS NULL),
    ROUND(COUNT(*) FILTER (WHERE dp.provider_key IS NOT NULL) * 1.0 / NULLIF(COUNT(*), 0), 4),
    CASE
        WHEN COUNT(*) FILTER (WHERE dp.provider_key IS NOT NULL) * 1.0 / NULLIF(COUNT(*), 0) >= 0.99
        THEN 'PASS' ELSE 'FAIL'
    END
FROM med_dw.fact_claim fc
LEFT JOIN med_dw.dim_provider dp
    ON fc.provider_key = dp.provider_key;


/* Check 4: no total_paid > total_allowed * 1.05 */
INSERT INTO med_dw.quality_report
SELECT
    'fact_claim paid amount within allowed tolerance',
    COUNT(*),
    COUNT(*) FILTER (WHERE total_paid <= total_allowed * 1.05),
    COUNT(*) FILTER (WHERE total_paid > total_allowed * 1.05),
    ROUND(COUNT(*) FILTER (WHERE total_paid <= total_allowed * 1.05) * 1.0 / NULLIF(COUNT(*), 0), 4),
    CASE
        WHEN COUNT(*) FILTER (WHERE total_paid <= total_allowed * 1.05) * 1.0 / NULLIF(COUNT(*), 0) >= 0.99
        THEN 'PASS' ELSE 'FAIL'
    END
FROM med_dw.fact_claim;


/* Check 5: dim_member no more than one current row */
WITH member_current AS (
    SELECT
        member_id,
        COUNT(*) AS current_count
    FROM med_dw.dim_member
    WHERE is_current = TRUE
    GROUP BY member_id
)
INSERT INTO med_dw.quality_report
SELECT
    'dim_member one current row per member',
    COUNT(*),
    COUNT(*) FILTER (WHERE current_count = 1),
    COUNT(*) FILTER (WHERE current_count <> 1),
    ROUND(COUNT(*) FILTER (WHERE current_count = 1) * 1.0 / NULLIF(COUNT(*), 0), 4),
    CASE
        WHEN COUNT(*) FILTER (WHERE current_count = 1) * 1.0 / NULLIF(COUNT(*), 0) >= 0.99
        THEN 'PASS' ELSE 'FAIL'
    END
FROM member_current;


/* Check 6: dim_provider no more than one current row */
WITH provider_current AS (
    SELECT
        provider_id,
        COUNT(*) AS current_count
    FROM med_dw.dim_provider
    WHERE is_current = TRUE
    GROUP BY provider_id
)
INSERT INTO med_dw.quality_report
SELECT
    'dim_provider one current row per provider',
    COUNT(*),
    COUNT(*) FILTER (WHERE current_count = 1),
    COUNT(*) FILTER (WHERE current_count <> 1),
    ROUND(COUNT(*) FILTER (WHERE current_count = 1) * 1.0 / NULLIF(COUNT(*), 0), 4),
    CASE
        WHEN COUNT(*) FILTER (WHERE current_count = 1) * 1.0 / NULLIF(COUNT(*), 0) >= 0.99
        THEN 'PASS' ELSE 'FAIL'
    END
FROM provider_current;


/* Check 7: every claim_id in fact_claim_line exists in fact_claim */
INSERT INTO med_dw.quality_report
SELECT
    'fact_claim_line claim_id exists in fact_claim',
    COUNT(*),
    COUNT(*) FILTER (WHERE fc.claim_id IS NOT NULL),
    COUNT(*) FILTER (WHERE fc.claim_id IS NULL),
    ROUND(COUNT(*) FILTER (WHERE fc.claim_id IS NOT NULL) * 1.0 / NULLIF(COUNT(*), 0), 4),
    CASE
        WHEN COUNT(*) FILTER (WHERE fc.claim_id IS NOT NULL) * 1.0 / NULLIF(COUNT(*), 0) >= 0.99
        THEN 'PASS' ELSE 'FAIL'
    END
FROM med_dw.fact_claim_line fcl
LEFT JOIN med_dw.fact_claim fc
    ON fcl.claim_id = fc.claim_id;


/* Check 8: orphaned procedure codes */
INSERT INTO med_dw.quality_report
SELECT
    'fact_claim_line procedure_key exists in dim_procedure',
    COUNT(*),
    COUNT(*) FILTER (WHERE dp.procedure_key IS NOT NULL),
    COUNT(*) FILTER (WHERE dp.procedure_key IS NULL),
    ROUND(COUNT(*) FILTER (WHERE dp.procedure_key IS NOT NULL) * 1.0 / NULLIF(COUNT(*), 0), 4),
    CASE
        WHEN COUNT(*) FILTER (WHERE dp.procedure_key IS NOT NULL) * 1.0 / NULLIF(COUNT(*), 0) >= 0.99
        THEN 'PASS' ELSE 'FAIL'
    END
FROM med_dw.fact_claim_line fcl
LEFT JOIN med_dw.dim_procedure dp
    ON fcl.procedure_key = dp.procedure_key;


/* Check 9: provider anachronistic claims */
INSERT INTO med_dw.quality_report
SELECT
    'provider anachronistic claims service_date before network_effective_date',
    COUNT(*),
    COUNT(*) FILTER (WHERE dd.full_date >= dp.network_effective_date),
    COUNT(*) FILTER (WHERE dd.full_date < dp.network_effective_date),
    ROUND(COUNT(*) FILTER (WHERE dd.full_date >= dp.network_effective_date) * 1.0 / NULLIF(COUNT(*), 0), 4),
    CASE
        WHEN COUNT(*) FILTER (WHERE dd.full_date >= dp.network_effective_date) * 1.0 / NULLIF(COUNT(*), 0) >= 0.99
        THEN 'PASS' ELSE 'FAIL'
    END
FROM med_dw.fact_claim fc
JOIN med_dw.dim_provider dp
    ON fc.provider_key = dp.provider_key
JOIN med_dw.dim_date dd
    ON fc.service_date_key = dd.date_key;


/* Final quality report */
SELECT
    check_name,
    total_rows,
    passed,
    failed,
    pass_rate,
    status
FROM med_dw.quality_report
ORDER BY check_name;


/* Final source volume verification */
SELECT 'members' AS source_table, COUNT(*) AS actual_count, 500000 AS expected_count FROM med_src.members
UNION ALL
SELECT 'member_plan_history', COUNT(*), 750000 FROM med_src.member_plan_history
UNION ALL
SELECT 'providers', COUNT(*), 15000 FROM med_src.providers
UNION ALL
SELECT 'provider_network_history', COUNT(*), 22000 FROM med_src.provider_network_history
UNION ALL
SELECT 'claims', COUNT(*), 2000000 FROM med_src.claims
UNION ALL
SELECT 'claim_lines', COUNT(*), 7500000 FROM med_src.claim_lines
UNION ALL
SELECT 'diagnosis_codes', COUNT(*), 12000 FROM med_src.diagnosis_codes
UNION ALL
SELECT 'procedure_codes', COUNT(*), 8500 FROM med_src.procedure_codes
UNION ALL
SELECT 'plan_types', COUNT(*), 8 FROM med_src.plan_types;


/* Final warehouse volume check */
SELECT 'dim_date' AS warehouse_table, COUNT(*) AS row_count FROM med_dw.dim_date
UNION ALL
SELECT 'dim_plan', COUNT(*) FROM med_dw.dim_plan
UNION ALL
SELECT 'dim_diagnosis', COUNT(*) FROM med_dw.dim_diagnosis
UNION ALL
SELECT 'dim_procedure', COUNT(*) FROM med_dw.dim_procedure
UNION ALL
SELECT 'dim_member', COUNT(*) FROM med_dw.dim_member
UNION ALL
SELECT 'dim_provider', COUNT(*) FROM med_dw.dim_provider
UNION ALL
SELECT 'fact_claim', COUNT(*) FROM med_dw.fact_claim
UNION ALL
SELECT 'fact_claim_line', COUNT(*) FROM med_dw.fact_claim_line
UNION ALL
SELECT 'etl_dead_letter_claim', COUNT(*) FROM med_dw.etl_dead_letter_claim;


/* ============================================================================
   END OF SCRIPT

   I built a healthcare claims data warehouse for MedInsure. The source OLTP
   database was too slow and unstable for analytics, so I created a dimensional
   warehouse with claim-header and claim-line fact tables. I generated synthetic
   source data, built Type 2 dimensions for members and providers, Type 1
   dimensions for diagnosis, procedure, and plan, and loaded facts using
   SCD-aware date-range joins. I then delivered the required analytical queries,
   optimization objects, and quality report.
   ============================================================================ */