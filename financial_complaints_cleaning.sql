-- ========================================================
-- 1. STAGING: DATA STAGING FILES EXTRACTION PIPELINE
-- ========================================================

LOAD DATA INFILE 'C:\\ProgramData\\MySQL\\MySQL Server 8.0\\Uploads\\consumer_complaints' 
INTO TABLE consumer_complaints 
FIELDS TERMINATED BY ',' 
ENCLOSED BY '"'
LINES TERMINATED BY '\r\n'
IGNORE 1 ROWS;

-- ========================================================
-- 2. SCHEMATICS: DIMENSION TABLES ARCHITECTURE SETUP
-- ========================================================

CREATE TABLE dim_issues (
    issue_id INT AUTO_INCREMENT PRIMARY KEY,
    issue VARCHAR(250),
    sub_issue VARCHAR(250) 
);

INSERT INTO dim_issues (issue, sub_issue)
SELECT DISTINCT
    TRIM(LOWER(COALESCE(NULLIF(issue, ''), 'unknown'))) AS issue,
    TRIM(LOWER(COALESCE(NULLIF(sub_issue, ''), 'unknown'))) AS sub_issue
FROM consumer_complaints;

CREATE TABLE dim_products (
    product_id INT AUTO_INCREMENT PRIMARY KEY,
    product VARCHAR(250) NOT NULL,
    sub_product VARCHAR(250) NOT NULL 	
);

INSERT INTO dim_products (product, sub_product)
SELECT DISTINCT
    TRIM(LOWER(COALESCE(NULLIF(product, ''), 'unknown'))) AS product,
    TRIM(LOWER(COALESCE(NULLIF(sub_product, ''), 'missing'))) AS sub_product
FROM consumer_complaints;

CREATE TABLE dim_companies (
    company_id INT AUTO_INCREMENT PRIMARY KEY,
    company VARCHAR(200),
    company_public_response VARCHAR(300),
    company_response_to_consumer VARCHAR(300)
);

INSERT INTO dim_companies (company, company_public_response, company_response_to_consumer)
SELECT DISTINCT
    TRIM(LOWER(COALESCE(company, 'missing'))) AS company,
    TRIM(LOWER(COALESCE(company_public_response, 'missing'))) AS company_public_response,
    TRIM(LOWER(COALESCE(company_response_to_consumer, 'missing'))) AS company_response_to_consumer
FROM consumer_complaints;

CREATE TABLE dim_locations (
    location_id INT AUTO_INCREMENT PRIMARY KEY,
    state CHAR(2),
    zipcode VARCHAR(150)
);

INSERT INTO dim_locations (state, zipcode)
SELECT DISTINCT
    CASE WHEN state IS NULL OR TRIM(state) = '' THEN '??' ELSE TRIM(state) END AS state,
    CASE WHEN zipcode IS NULL OR UPPER(TRIM(zipcode)) = '' THEN 'missing' ELSE TRIM(zipcode) END AS zipcode
FROM consumer_complaints;

CREATE TABLE dim_submitted (
    submitted_id INT AUTO_INCREMENT PRIMARY KEY,
    submitted_via VARCHAR(100)
);

INSERT INTO dim_submitted (submitted_via)
SELECT DISTINCT
    TRIM(submitted_via) AS submitted_via
FROM consumer_complaints 
WHERE submitted_via IS NOT NULL AND TRIM(submitted_via) <> '';

CREATE TABLE dim_consumer_behavior (
    consumer_behavior_id INT AUTO_INCREMENT PRIMARY KEY,
    timely_response VARCHAR(50),
    consumer_disputed VARCHAR(50)
);

INSERT INTO dim_consumer_behavior (timely_response, consumer_disputed)
SELECT DISTINCT
    COALESCE(NULLIF(TRIM(timely_response), ''), 'unknown'),
    COALESCE(NULLIF(TRIM(consumer_disputed), ''), 'unknown')
FROM consumer_complaints;
 
CREATE TABLE dim_date (
    date_id DATE PRIMARY KEY,
    year INT,
    month INT,
    month_name VARCHAR(20),
    day INT,
    day_of_week INT,
    day_name VARCHAR(20),
    quarter INT
);

INSERT INTO dim_date (date_id, year, month, month_name, day, day_of_week, day_name, quarter)
SELECT DISTINCT
    STR_TO_DATE(d, '%m/%d/%Y') AS date_id,
    YEAR(STR_TO_DATE(d, '%m/%d/%Y')),
    MONTH(STR_TO_DATE(d, '%m/%d/%Y')),
    MONTHNAME(STR_TO_DATE(d, '%m/%d/%Y')),
    DAY(STR_TO_DATE(d, '%m/%d/%Y')),
    DAYOFWEEK(STR_TO_DATE(d, '%m/%d/%Y')),
    DAYNAME(STR_TO_DATE(d, '%m/%d/%Y')),
    QUARTER(STR_TO_DATE(d, '%m/%d/%Y'))
FROM (
    SELECT date_received AS d FROM consumer_complaints WHERE date_received IS NOT NULL AND date_received <> ''
    UNION
    SELECT date_sent_to_company FROM consumer_complaints WHERE date_sent_to_company IS NOT NULL AND date_sent_to_company <> ''
) dates;

-- ========================================================
-- 3. CORE ARCHITECTURE: MAIN FACT TABLE SETUP
-- ========================================================

CREATE TABLE fact_complaints (
    complaint_id INT PRIMARY KEY,
    date_received_id DATE,
    date_sent_to_company_id DATE,
    product_id INT,
    issue_id INT,
    company_id INT,
    location_id INT,
    submitted_id INT,
    consumer_behavior_id INT,
    tags VARCHAR(100), 
    consumer_consent_provided VARCHAR(100),
    consumer_complaint_narrative TEXT 
);

-- ========================================================
-- 4. CORRELATION & EXECUTION: DEPENDENCIES JOIN LOADING
-- ========================================================

INSERT INTO fact_complaints
SELECT 
    c.complaint_id,
    dr.date_id AS date_received_id,
    ds.date_id AS date_sent_to_company_id,
    p.product_id,
    i.issue_id,
    comp.company_id,
    l.location_id,
    s.submitted_id,
    cb.consumer_behavior_id,
    COALESCE(NULLIF(TRIM(c.tags), ''), 'missing') AS tags,
    COALESCE(NULLIF(TRIM(c.consumer_consent_provided), ''), 'missing') AS consumer_consent_provided,
    COALESCE(c.consumer_complaint_narrative, 'missing') AS consumer_complaint_narrative
FROM consumer_complaints c
LEFT JOIN dim_products p ON 
    TRIM(LOWER(COALESCE(NULLIF(c.product, ''), 'unknown'))) = p.product AND
    TRIM(LOWER(COALESCE(NULLIF(c.sub_product, ''), 'missing'))) = p.sub_product
LEFT JOIN dim_issues i ON
    TRIM(LOWER(COALESCE(NULLIF(c.issue, ''), 'unknown'))) = i.issue AND
    TRIM(LOWER(COALESCE(NULLIF(c.sub_issue, ''), 'unknown'))) = i.sub_issue
LEFT JOIN dim_companies comp ON 
    TRIM(LOWER(COALESCE(c.company, 'missing'))) = comp.company AND 
    TRIM(LOWER(COALESCE(c.company_public_response, 'missing'))) = comp.company_public_response AND
    TRIM(LOWER(COALESCE(c.company_response_to_consumer, 'missing'))) = comp.company_response_to_consumer
LEFT JOIN dim_locations l ON 
    CASE WHEN c.state IS NULL OR TRIM(c.state) = '' THEN '??' ELSE TRIM(c.state) END = l.state AND 
    CASE WHEN c.zipcode IS NULL OR UPPER(TRIM(c.zipcode)) = '' THEN 'missing' ELSE TRIM(c.zipcode) END = l.zipcode
LEFT JOIN dim_submitted s ON 
    TRIM(c.submitted_via) = s.submitted_via
LEFT JOIN dim_consumer_behavior cb ON 
    COALESCE(NULLIF(TRIM(c.timely_response), ''), 'unknown') = cb.timely_response AND 
    COALESCE(NULLIF(TRIM(c.consumer_disputed), ''), 'unknown') = cb.consumer_disputed
LEFT JOIN dim_date dr 
    ON STR_TO_DATE(NULLIF(TRIM(c.date_received), ''), '%m/%d/%Y') = dr.date_id 
LEFT JOIN dim_date ds 
    ON STR_TO_DATE(NULLIF(TRIM(c.date_sent_to_company), ''), '%m/%d/%Y') = ds.date_id;
