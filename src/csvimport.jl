"""
Cohort CSV parsing, row-level validation and transactional import.

Fixed template: `name, channel, signup_week, size, week_1 .. week_8`
(weeks up to `week_52` are accepted). Every row is validated before anything is
written; one bad row rejects the whole file so an import is all-or-nothing.
"""
module CSVImport

using Dates

using ..Models
using ..DB

export REQUIRED_COLUMNS, ParsedCohort, RowError, parse_cohorts, import_cohorts,
       template_csv, MAX_UPLOAD_BYTES, MAX_ROWS

const REQUIRED_COLUMNS = ["name", "channel", "signup_week", "size"]
const WEEK_COLUMN_PATTERN = r"^week_([0-9]+)$"
const MAX_UPLOAD_BYTES = 2 * 1024 * 1024
const MAX_ROWS = 500

struct ParsedCohort
    line::Int
    name::String
    channel::String
    signup_week::String
    size::Int
    weeks::Dict{Int,Int}
end

struct RowError
    line::Int
    message::String
end

"The CSV template offered for download next to the upload form."
function template_csv()
    header = "name,channel,signup_week,size,week_1,week_2,week_3,week_4,week_5,week_6,week_7,week_8"
    rows = [
        "September signups,Organic Search,2024-09-02,1240,612,455,372,318,281,254,231,214",
        "September signups,Paid Search,2024-09-02,860,352,241,188,152,131,115,102,94",
        "October signups,Content,2024-10-07,1510,786,601,498,431,388,352,321,299",
    ]
    string(header, "\n", join(rows, "\n"), "\n")
end

"Normalise a header cell: lowercase, strip spaces and BOM."
function normalise_header(cell)
    text = cell === nothing ? "" : strip(String(cell))
    text = replace(text, "\ufeff" => "")
    lowercase(replace(text, r"\s+" => "_"))
end

"Parse `YYYY-MM-DD` (or `MM/DD/YYYY`) into a stored ISO week-start date."
function parse_week(raw::AbstractString)
    text = strip(String(raw))
    isempty(text) && return nothing
    for format in (dateformat"yyyy-mm-dd", dateformat"yyyy/mm/dd", dateformat"mm/dd/yyyy")
        parsed = tryparse(Date, text, format)
        parsed === nothing || return string(parsed - Dates.Day(Dates.dayofweek(parsed) - 1))
    end
    nothing
end

"Coerce a cell to a non-negative integer, or `nothing`."
function parse_count(raw)
    text = strip(String(raw === nothing ? "" : raw))
    isempty(text) && return nothing
    text = replace(text, "," => "")
    value = tryparse(Float64, text)
    value === nothing && return nothing
    (isnan(value) || value < 0) && return nothing
    round(Int, value)
end

"""
    parse_cohorts(text)

Parse CSV text into `(cohorts, errors, warnings)`. Any error means nothing may be
imported. Blank lines and a UTF-8 BOM are tolerated.
"""
function parse_cohorts(text::AbstractString)
    raw = replace(String(text), "\r\n" => "\n", "\r" => "\n")
    lines = split(raw, '\n')
    cohorts = ParsedCohort[]
    errors = RowError[]
    warnings = String[]

    header_index = findfirst(line -> !isempty(strip(line)), lines)
    if header_index === nothing
        push!(errors, RowError(0, "The file is empty."))
        return (cohorts, errors, warnings)
    end

    header_cells = normalise_header.(split(lines[header_index], ','))
    missing_columns = [column for column in REQUIRED_COLUMNS if !(column in header_cells)]
    if !isempty(missing_columns)
        push!(errors, RowError(header_index,
            "Missing required column(s): $(join(missing_columns, ", ")). Expected name, channel, signup_week, size, week_1..week_8."))
        return (cohorts, errors, warnings)
    end

    column_index = Dict(column => index for (index, column) in enumerate(header_cells))
    week_columns = Tuple{Int,Int}[]
    for column in header_cells
        matched = match(WEEK_COLUMN_PATTERN, column)
        matched === nothing && continue
        week = parse(Int, matched.captures[1])
        (1 <= week <= 52) || continue
        push!(week_columns, (week, column_index[column]))
    end
    sort!(week_columns, by = first)

    if isempty(week_columns)
        push!(warnings, "No week_1..week_52 columns found — cohorts will import without retention weeks.")
    end

    seen_names = Set{String}()
    data_rows = 0

    for (offset, line) in enumerate(lines[header_index+1:end])
        line_number = header_index + offset
        isempty(strip(line)) && continue
        data_rows += 1
        if data_rows > MAX_ROWS
            push!(errors, RowError(line_number, "Too many rows — the importer accepts at most $MAX_ROWS cohorts per file."))
            break
        end

        cells = split(line, ',')
        cell(column) = get(cells, get(column_index, column, 0), "")

        name = strip(replace(String(cell("name")), "\"" => ""))
        channel = strip(replace(String(cell("channel")), "\"" => ""))
        week_raw = strip(replace(String(cell("signup_week")), "\"" => ""))
        size = parse_count(cell("size"))

        row_failed = false
        if isempty(name)
            push!(errors, RowError(line_number, "`name` is required."))
            row_failed = true
        elseif length(name) > 80
            push!(errors, RowError(line_number, "`name` must be 80 characters or fewer."))
            row_failed = true
        end
        if isempty(channel)
            push!(errors, RowError(line_number, "`channel` is required."))
            row_failed = true
        end
        week = parse_week(week_raw)
        if week === nothing
            push!(errors, RowError(line_number, "`signup_week` must be a date such as 2024-09-02 (got \"$week_raw\")."))
            row_failed = true
        end
        if size === nothing || size <= 0
            push!(errors, RowError(line_number, "`size` must be a positive whole number."))
            row_failed = true
        end

        weeks = Dict{Int,Int}()
        if !row_failed
            for (week_index, column) in week_columns
                raw_cell = get(cells, column, "")
                text_value = strip(String(raw_cell))
                isempty(text_value) && continue
                retained = parse_count(raw_cell)
                if retained === nothing
                    push!(errors, RowError(line_number, "week_$(week_index) must be a non-negative number."))
                    row_failed = true
                    continue
                end
                if retained > size
                    push!(errors, RowError(line_number, "week_$(week_index) retained users ($retained) exceed the cohort size ($size)."))
                    row_failed = true
                    continue
                end
                weeks[week_index] = retained
            end
        end

        if !row_failed
            key = lowercase(name) * "|" * week
            if key in seen_names
                push!(warnings, "Line $line_number duplicates \"$name\" for week $week — it will be imported as a separate cohort.")
            end
            push!(seen_names, key)
            push!(cohorts, ParsedCohort(line_number, name, channel, week, size, weeks))
        end
    end

    if data_rows == 0
        push!(errors, RowError(header_index, "The file has a header but no data rows."))
    end

    (cohorts, errors, warnings)
end

"""
    import_cohorts(user_id, cohorts)

Insert every parsed cohort and its retention weeks in one transaction.
Returns the number of cohorts created.
"""
function import_cohorts(user_id::Integer, cohorts::Vector{ParsedCohort})
    isempty(cohorts) && return 0
    transaction() do _
        for parsed in cohorts
            cohort_id = Models.create_cohort(user_id;
                name = parsed.name, channel = parsed.channel,
                signup_week = parsed.signup_week, size = parsed.size)
            for (week, retained) in parsed.weeks
                Models.upsert_retention_week(cohort_id, week, retained)
            end
        end
    end
    length(cohorts)
end

end
