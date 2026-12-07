/* Group 3. Diabetes and first colorectal cancer diagnosis, NHIS 2022-2025.
   Run from the top using the prepared nhisadultcomb.sas7bdat file.
   Use M:\ for data_folder if running with the original mapped drive.
   Set output_folder to an existing folder where SAS can write. */

%let data_folder = C:\Users\59545\Downloads\PHC6001;
%let output_folder = &data_folder;

libname mydata "&data_folder";

data df;
    set mydata.nhisadultcomb;
    id = _n_;
    wtfa_adj = WTFA_A / 4;
run;

/* 1. Keep adults with valid survey design information. */
data df1;
    set df;
    indicator = 1;
    if AGEP_A < 18 or missing(AGEP_A)
       or missing(PSTRAT) or missing(PPSU) or wtfa_adj <= 0
    then indicator = 0;
run;

/* 2. Keep respondents with CRC history or no cancer history. */
data df2;
    set df1;
    if colcanstat not in (1, 2) then indicator = 0;
run;

/* 3. Require known diabetes status from the study data. */
data df3;
    set df2;
    if DIBEV_A not in (1, 2) then indicator = 0;
run;

/* 4. Exclude known type 1 or other diabetes. */
data df4;
    set df3;
    if DIBTYPE_A in (1, 3) then indicator = 0;
run;

/* 5. Require known birthplace, complete covariates and applicable ages.
      Years lived in the US are optional. */
data df5;
    set df4;
    length race $10;

    if RACEALLP_A = 1 and HISP_A = 2 then race = 'NHW';
    else if RACEALLP_A = 2 and HISP_A = 2 then race = 'NHB';
    else if HISP_A = 1 then race = 'HISP';
    else if missing(RACEALLP_A) then race = 'Missing';
    else race = 'Other';

    if NATUSBORN_A not in (1, 2) or missing(SEX_A) or race = 'Missing'
       or missing(BMICAT_A) or missing(NOTCOV_A) or missing(SRVY_YR)
       or (colcanstat = 1 and missing(COLRCAGETC_A))
       or (DIBEV_A = 1 and missing(DIBAGETC_A))
    then indicator = 0;
run;

title 'Cohort check: 114,017 source adults, 92,253 eligible, 764 CRC histories';
proc sql;
    select count(*) as Source_N format=comma12.,
           sum(indicator = 1) as Eligible_N format=comma12.,
           sum(indicator = 1 and colcanstat = 1)
               as Eligible_CRC_N format=comma12.
    from df5;
quit;
title;

/* CRC diagnosis age check. */
proc format;
    value g3dxage 85 = '85+' other = [best12.];
    value g3age 1 = 'Before age 18' 2 = 'Ages 18-84' 3 = 'Age 85+'
                9 = 'Missing or invalid age';
    value g3group 1 = 'CRC history' 2 = 'Never had cancer';
    value g3dm 1 = 'Yes' 2 = 'No';
    value g3sex 1 = 'Male' 2 = 'Female';
    value $g3race 'HISP' = 'Hispanic' 'NHB' = 'Non-Hispanic Black'
                  'NHW' = 'Non-Hispanic White' 'Other' = 'Other non-Hispanic race';
    value g3bmi 1 = 'Underweight (<18.5)' 2 = 'Healthy weight (18.5 to <25)'
                3 = 'Overweight (25 to <30)' 4 = 'Obesity (30 or higher)';
    value g3birth 1 = 'U.S. or U.S. territory born' 2 = 'Foreign-born';
    value g3ins 1 = 'Uninsured' 2 = 'Insured';
run;

data work.crc_dx_age_check;
    set df5;
    where indicator = 1 and colcanstat = 1;

    if 1 <= COLRCAGETC_A and COLRCAGETC_A < 18 then crc_dx_age_group = 1;
    else if 18 <= COLRCAGETC_A and COLRCAGETC_A < 85 then crc_dx_age_group = 2;
    else if COLRCAGETC_A = 85 then crc_dx_age_group = 3;
    else crc_dx_age_group = 9;

    format COLRCAGETC_A g3dxage. crc_dx_age_group g3age.;
run;

title 'Reported ages at CRC diagnosis';
proc freq data=work.crc_dx_age_check order=internal;
    tables COLRCAGETC_A crc_dx_age_group / missing nocum nopercent;
run;
title;

/* Prepare the Table 1 domains and the diagnosis timing variables. */
data work.table1_input;
    set df5;

    t1_group = 0;
    if indicator = 1 then t1_group = colcanstat;

    /* DIBEV_A is used as supplied for Table 1. Restore the retained
       post-CRC diabetes diagnosis ages for timing and recency. */
    restored_history = (DIBEV_A = 2 and colcanstat = 1
        and not missing(COLRCAGETC_A) and DIBAGETC_A > COLRCAGETC_A + 1);
    dm_history = (DIBEV_A = 1 or restored_history = 1);
    if colcanstat = 1 then crc = 1;
    else if colcanstat = 2 then crc = 0;

    diagnosis_age_consistent =
        (crc ne 1 or (1 <= COLRCAGETC_A and COLRCAGETC_A <= 85
                      and COLRCAGETC_A <= AGEP_A))
        and (dm_history ne 1 or (1 <= DIBAGETC_A and DIBAGETC_A <= 85
                                and DIBAGETC_A <= AGEP_A));

    dm_years_since_dx = .;
    crc_years_since_dx = .;
    crc_min_person_years = .;
    /* Recency uses exact ages. The post-CRC total uses recorded lower bounds. */
    if 18 <= AGEP_A and AGEP_A < 85 then do;
        if dm_history = 1 and 1 <= DIBAGETC_A and DIBAGETC_A <= AGEP_A
        then dm_years_since_dx = AGEP_A - DIBAGETC_A;
        if crc = 1 and 1 <= COLRCAGETC_A and COLRCAGETC_A <= AGEP_A
        then crc_years_since_dx = AGEP_A - COLRCAGETC_A;
    end;
    if t1_group = 1 then crc_min_person_years = AGEP_A - COLRCAGETC_A;

    label AGEP_A = 'Age at interview'
          dm_years_since_dx = 'Years since diabetes diagnosis'
          crc_years_since_dx = 'Years since CRC diagnosis'
          crc_min_person_years = 'Minimum person-years since CRC diagnosis';
run;

%let t1_vars = DIBEV_A SEX_A race SRVY_YR BMICAT_A NATUSBORN_A NOTCOV_A;
%let t1_ages = AGEP_A dm_years_since_dx crc_years_since_dx;
%let t1_formats = DIBEV_A g3dm. SEX_A g3sex. race $g3race. SRVY_YR 4.
                  BMICAT_A g3bmi. NATUSBORN_A g3birth. NOTCOV_A g3ins.;

/* Table 1A. Weighted percentages, means and design-based SEs.
   Keep indicator = 0 in the survey design. */
ods exclude all;
ods output Domain=work.table1_raw;
proc surveymeans data=work.table1_input missing nomcar mean stderr;
    strata PSTRAT;
    cluster PPSU;
    weight wtfa_adj;
    class &t1_vars;
    var &t1_vars &t1_ages;
    format &t1_formats indicator 1. t1_group 1.;
    domain indicator('1') t1_group('1' '2');
run;
ods output close;
ods exclude none;

data work.table1a;
    set work.table1_raw;
    length Group $20 Unit $12;

    if indicator = 1 then Group = 'Overall';
    else if t1_group = 1 then Group = 'CRC history';
    else if t1_group = 2 then Group = 'Never had cancer';
    else delete;
    if missing(Mean) then delete;

    if upcase(VarName) in ('AGEP_A', 'DM_YEARS_SINCE_DX', 'CRC_YEARS_SINCE_DX') then do;
        Estimate = Mean;
        SE = StdErr;
        Unit = 'Years';
    end;
    else do;
        Estimate = 100 * Mean;
        SE = 100 * StdErr;
        Unit = 'Percent';
    end;
    keep Group VarName VarLevel Estimate SE Unit;
run;

title 'Table 1A. Survey-weighted participant characteristics';
proc print data=work.table1a noobs label;
    var Group VarName VarLevel Estimate SE Unit;
    label VarName = 'Characteristic' VarLevel = 'Category'
          Estimate = 'Weighted estimate' SE = 'Standard error';
    format Estimate SE 10.2;
run;
title;

/* Supplementary Table S1. Unweighted counts, column percentages, means and SDs. */
title 'Table S1. Unweighted categorical characteristics: overall';
proc freq data=work.table1_input;
    where indicator = 1;
    tables &t1_vars / nocum;
    format &t1_formats;
run;

title 'Table S1. Unweighted categorical characteristics: by CRC history';
proc freq data=work.table1_input;
    where indicator = 1;
    tables (&t1_vars)*t1_group / norow nopercent;
    format &t1_formats t1_group g3group.;
run;

title 'Table S1. Unweighted age and time since diagnosis';
proc means data=work.table1_input n mean std maxdec=2;
    where indicator = 1;
    class t1_group;
    var &t1_ages;
    format t1_group g3group.;
run;
title;

/* Table 1B. Minimum person-years since CRC diagnosis, for all 764 cases.
   Age 85 is the lower bound for 85+. When both ages are 85+, the
   minimum interval is zero. */
title 'Table 1B. Checks on ages and minimum post-CRC person-years';
proc sql;
    select count(*) as CRC_cases,
           count(crc_years_since_dx) as CRC_with_exact_ages,
           sum(crc_years_since_dx) as Person_years_with_exact_ages,
           sum(crc_min_person_years) as Minimum_person_years
    from work.table1_input
    where t1_group = 1;
quit;

title 'Table 1B. Unweighted minimum post-CRC person-years';
proc summary data=work.table1_input;
    where t1_group = 1;
    class &t1_vars;
    types () &t1_vars;
    var crc_min_person_years;
    format &t1_formats;
    output out=work.table1b_unweighted(drop=_type_ rename=(_freq_=CRC_cases))
        sum=Unweighted_person_years;
run;
proc print data=work.table1b_unweighted noobs;
run;

title 'Table 1B. Weighted minimum post-CRC person-years and SE of the total';
ods select Domain;
ods output Domain=work.table1b_weighted;
proc surveymeans data=work.table1_input missing nomcar nobs sum std;
    strata PSTRAT;
    cluster PPSU;
    weight wtfa_adj;
    var crc_min_person_years;
    format &t1_formats t1_group 1.;
    domain t1_group('1')
           t1_group('1')*DIBEV_A
           t1_group('1')*SEX_A
           t1_group('1')*race
           t1_group('1')*SRVY_YR
           t1_group('1')*BMICAT_A
           t1_group('1')*NATUSBORN_A
           t1_group('1')*NOTCOV_A;
run;
ods output close;
ods select all;
title;

/* Export the full design for the Cox models, risk person-years, both
   time-updated curves and PH diagnostics in Group3_Final_Survival.R.
   Example: Rscript Group3_Final_Survival.R "C:\path\group3_survival_input.csv"
   The R script uses the survey and survival packages. */
data _null_;
    set work.table1_input;
    file "&output_folder\group3_survival_input.csv" dsd dlm=',' lrecl=1024;
    if _n_ = 1 then put
        'id,indicator,PSTRAT,PPSU,wtfa_adj,crc,AGEP_A,COLRCAGETC_A,DIBAGETC_A,dm_history,restored_history,diagnosis_age_consistent,SEX_A,race,NOTCOV_A,SRVY_YR,BMICAT_A,NATUSBORN_A';
    format id indicator PSTRAT PPSU crc AGEP_A COLRCAGETC_A DIBAGETC_A
           dm_history restored_history diagnosis_age_consistent SEX_A NOTCOV_A
           SRVY_YR BMICAT_A NATUSBORN_A best12. wtfa_adj best32. race $10.;
    put id indicator PSTRAT PPSU wtfa_adj :best32. crc AGEP_A COLRCAGETC_A DIBAGETC_A
        dm_history restored_history diagnosis_age_consistent SEX_A race NOTCOV_A
        SRVY_YR BMICAT_A NATUSBORN_A;
run;
