--[[
accreditation.lua: Quarto filter for accreditation compliance reports.

Word documents are converted to Markdown by ConvertFrom-Docx-To-Md.ps1 with pandoc's
docx+styles reader, so Word paragraph and character styles arrive here as
custom-style attributes. This filter turns those styles into links and lists:

  Link to Artifact (and its Assessment, Review, Job Description, Resume variants)
      -> a link to the evidence PDF, also added to the standard's Sources list
  Link to Standard -> a link to another standard (or a section of one)
  Unit Code        -> remembered for Assessment and Review artifact names, then removed
  Sources          -> the numbered list of every evidence file linked in the standard
  Hyperlink        -> a Word hyperlink to the evidence store, rewritten to the local copy

It also makes the output more accessible:
  - images get alt text from their Word description (fig-alt), or a warning if they have none
  - links that open a new tab say so to screen readers (HTML)
  - checked and unchecked boxes get spoken labels (HTML)

Output is built as pandoc elements rather than raw HTML or LaTeX, so pandoc handles
escaping and the same code serves HTML, Typst, and LaTeX.

Options go under `accreditation:` in _quarto.yml, as a map or as a list of one-key maps.
]]

local EXT = "accreditation"

----------------------------------------------------------------------------
-- Options
----------------------------------------------------------------------------

local opt = {
    -- Links to artifacts open in this target in HTML ("_blank" = new tab).
    target = "_blank",
    -- Add #page=N to artifact links when the text ends with " - Page N".
    page = false,
    -- JSON file with the standards and core requirements for this edition of the Principles.
    principles_file = "principles/reaffirmation.json",

    sources_style = "Sources",
    sources_path = "documents",
    sources_sorted = true,
    sources_as_filename = false,

    standards_path = "requirements",
    -- Suffix on file and folder names of core requirements, e.g. " (CR)".
    standards_core_suffix = "",

    link_to_artifact_style = "Link to Artifact",
    link_standard_style = "Link to Standard",
    -- Character styles for job descriptions and resumes. The older names
    -- "Link to Artifact - Job Description" and "Link to Artifact - Resume" also work.
    link_to_job_style = "Link to Job Description",
    link_to_resume_style = "Link to Resume",
    unitcode_style = "Unit Code",

    link_to_artifact_assessment_style = "Assessment",
    link_to_artifact_assessment_sep = "_",
    link_to_artifact_assessment_suffix = "",

    link_to_artifact_review_style = "Review",
    link_to_artifact_review_sep = "_",
    link_to_artifact_review_suffix = "_PR",

    link_to_artifact_job_prefix = "Job Description",
    link_to_artifact_job_prefix_sep = " - ",
    link_to_artifact_job_suffix = "",
    link_to_artifact_job_suffix_sep = "",

    link_to_artifact_resume_prefix = "Resume",
    link_to_artifact_resume_prefix_sep = " - ",
    link_to_artifact_resume_suffix = "",
    link_to_artifact_resume_suffix_sep = "",

    -- Part of a Word hyperlink's URL that comes just before the evidence path.
    hyperlink_evidence_path = "",
    -- Replace spaces (and %20) in artifact paths with dashes.
    replace_spaces = true,

    -- Folder (relative to the PDF) that holds the website, used for evidence links in the PDF.
    site_path = "_site",

    -- Spoken after links that open a new tab (HTML only). Set to "" to turn off.
    new_tab_note = " (opens in a new tab)",

    -- LaTeX only: the part number to give the QEP.
    qep_part_content = "QEP",
    qep_part_number = 99,

    -- "debug" logs every trace category; otherwise only those in trace_options.
    debug_lua = "",
    trace_options = {},
}

-- Older option names that still work.
local aliases = {
    link_artifact_style = "link_to_artifact_style",
}

-- Options from earlier versions that no longer do anything (the Sources list is now
-- a real list in every format). Accepted without a warning so old configs still render.
local retired = {
    sources_header = true, standards_target = true, judgment_style = true,
    sources_html_open = true, sources_html_start = true, sources_html_end = true, sources_html_close = true,
    sources_pdf_open = true, sources_pdf_start = true, sources_pdf_end = true, sources_pdf_close = true,
    name = true,
}

----------------------------------------------------------------------------
-- State for the document being rendered
----------------------------------------------------------------------------

local fmt = "other"          -- "html", "typst", "latex", or "other"
local project_dir = "."
local input_dir = "."
local to_root = "."           -- relative path from the input file's folder to the project folder

local core_standards = {}     -- set of "Standard 06.1" style names
local trace_set = {}
local trace_all = false

-- The standard (level-1 heading) currently being processed.
local chapter = {
    heading = "",       -- "Standard 3.1"
    heading_zero = "",  -- "Standard 03.1"
    id = "",            -- "standard-3.1"
    sources_sub = "",   -- evidence subfolder, "Standard 03.1"
}
local unit_code = ""
local sources = {}          -- { key = sort key, link = pandoc.Link }
local sources_seen = {}
local dir_cache = {}

----------------------------------------------------------------------------
-- Helpers
----------------------------------------------------------------------------

local stringify = pandoc.utils.stringify

local function trace(category, msg)
    if trace_all or trace_set[category] then
        quarto.log.debug(EXT .. ": [" .. category .. "]: " .. msg)
    end
end

local function warn(msg)
    quarto.log.warning(EXT .. ": " .. msg)
end

-- Where a problem is, for warnings: the standard being processed, or the file name.
local function where()
    if chapter.heading ~= "" then
        return chapter.heading
    end
    return pandoc.path.filename(quarto.doc.input_file)
end

local function starts_with(s, prefix)
    return s:sub(1, #prefix) == prefix
end

local function slashes(path)
    return (path:gsub("\\", "/"))
end

local function dashes(s)
    if opt.replace_spaces then
        return (s:gsub(" ", "-"):gsub("%%20", "-"))
    end
    return s
end

local function file_exists(path)
    local fh = io.open(path, "r")
    if fh then
        fh:close()
        return true
    end
    return false
end

-- List a folder once and remember the answer.
local function dir_files(dir)
    if dir_cache[dir] == nil then
        local ok, files = pcall(pandoc.system.list_directory, dir)
        local set = {}
        if ok then
            for _, f in ipairs(files) do
                set[f] = true
            end
        end
        dir_cache[dir] = { ok = ok, files = set }
    end
    return dir_cache[dir]
end

-- Pad the first number after the prefix to two digits:
-- "Standard 5.4" -> "Standard 05.4", "Standard 22" -> "Standard 22", "Standard 6.2.b" -> "Standard 06.2.b".
local function insert_zero(prefix, str)
    if str == nil then
        str, prefix = prefix, "Standard "
    end
    local prefix_pat = "^" .. prefix:gsub("%p", "%%%0")
    local major, rest = str:match(prefix_pat .. "(%d+)(.*)$")
    if major == nil then
        return str
    end
    return prefix .. string.format("%02d", tonumber(major)) .. rest
end

-- "Standard 03.1" -> "standard-3.1": the identifier pandoc gives the heading "Standard 3.1".
local function standard_id(name)
    return (name:lower():gsub(" ", "-"):gsub("^(standard%-)0+(%d)", "%1%2"))
end

-- Quarto rewrites relative paths in project metadata to be relative to the file being
-- rendered. Turn such a path back into one relative to the project folder.
local function project_relative(value)
    if value == "" or pandoc.path.is_absolute(value) then
        return value
    end
    local from_input = pandoc.path.normalize(pandoc.path.join({ input_dir, value }))
    local from_project = pandoc.path.normalize(pandoc.path.join({ project_dir, value }))
    if not file_exists(from_project) and file_exists(from_input) then
        return slashes(pandoc.path.make_relative(from_input, project_dir))
    end
    return slashes(value)
end

local function meta_value(v)
    local t = pandoc.utils.type(v)
    if t == "boolean" or t == "number" then
        return v
    elseif t == "List" then
        local out = {}
        for _, item in ipairs(v) do
            table.insert(out, stringify(item))
        end
        return out
    end
    return stringify(v)
end

local explicit = {}   -- options set in _quarto.yml

local function set_option(key, value)
    key = aliases[key] or key
    if retired[key] then
        return
    end
    local default = opt[key]
    if default == nil then
        warn("unknown option '" .. tostring(key) .. "' ignored")
        return
    end
    value = meta_value(value)
    if type(default) == "boolean" and type(value) ~= "boolean" then
        value = (tostring(value):lower() == "true")
    elseif type(default) == "number" then
        value = tonumber(value) or default
    elseif type(default) == "table" and type(value) ~= "table" then
        value = { value }
    end
    opt[key] = value
    explicit[key] = true
    trace("META", key .. " = " .. (type(value) == "table" and table.concat(value, ", ") or tostring(value)))
end

-- report.json (written by Setup-Report.ps1) names the principles file for this report.
-- It is used unless _quarto.yml sets principles_file.
local function principles_from_report()
    local fh = io.open(pandoc.path.join({ project_dir, "report.json" }), "r")
    if fh == nil then
        return
    end
    local text = fh:read("a")
    fh:close()
    local ok, report = pcall(pandoc.json.decode, text, false)
    if ok and type(report) == "table" and type(report.principles_file) == "string" and report.principles_file ~= "" then
        opt.principles_file = report.principles_file
        trace("META", "principles_file from report.json = " .. report.principles_file)
    end
end

local function read_options(meta)
    local raw = meta[EXT]
    if raw == nil then
        raw = {}
    end
    if pandoc.utils.type(raw) == "List" then
        for _, item in ipairs(raw) do
            if type(item) == "table" then
                for k, v in pairs(item) do
                    set_option(k, v)
                end
            end
        end
    elseif type(raw) == "table" then
        for k, v in pairs(raw) do
            set_option(k, v)
        end
    end

    if not explicit.principles_file then
        principles_from_report()
    end

    -- "\\{ }(CR)" was the old way to get a leading space past YAML and pandoc.
    opt.standards_core_suffix = opt.standards_core_suffix:gsub("{(.+)}", "%1")
    opt.sources_path = project_relative(opt.sources_path)
    opt.standards_path = project_relative(opt.standards_path)
    opt.principles_file = project_relative(opt.principles_file)
end

local function load_core_standards()
    core_standards = {}
    local path = opt.principles_file
    if not pandoc.path.is_absolute(path) then
        path = pandoc.path.join({ project_dir, path })
    end
    local fh = io.open(path, "r")
    if fh == nil then
        warn("principles file not found (" .. path .. "); no core requirements set")
        return
    end
    local text = fh:read("a")
    fh:close()

    local ok, principles = pcall(pandoc.json.decode, text, false)
    if not ok or type(principles) ~= "table" then
        warn("could not read principles file (" .. path .. ")")
        return
    end
    for _, num in ipairs(principles.core_requirements or {}) do
        core_standards[insert_zero("Standard ", "Standard " .. tostring(num))] = true
    end
end

local function is_core(name)
    return core_standards[name] == true
end

-- Build a link. Links that open a new tab get rel="noopener" and, for screen readers,
-- a visually hidden note saying so.
local function make_link(text, target, new_tab)
    local content = pandoc.Inlines(text)
    local attr = pandoc.Attr()
    if fmt == "html" and new_tab then
        attr.attributes.target = opt.target
        attr.attributes.rel = "noopener"
        if opt.new_tab_note ~= "" then
            content:insert(pandoc.Span(opt.new_tab_note, pandoc.Attr("", { "visually-hidden" })))
        end
    end
    return pandoc.Link(content, target, "", attr)
end

-- Path from the current output to the evidence folder for this standard.
local function evidence_href(sub_dir, file, page)
    local rel = opt.sources_path
    if sub_dir ~= "" then
        rel = rel .. "/" .. sub_dir
    end
    rel = rel .. "/" .. file
    if fmt == "html" then
        rel = to_root .. "/" .. rel
    elseif fmt == "typst" or fmt == "latex" then
        -- The PDF sits next to the website folder in the final report.
        rel = "./" .. opt.site_path .. "/" .. rel
    end
    rel = pandoc.path.normalize(rel)
    rel = slashes(rel)
    if fmt ~= "html" and not starts_with(rel, ".") then
        rel = "./" .. rel
    end
    return rel .. page
end

local function add_source(key, text, target)
    if sources_seen[key] then
        return
    end
    sources_seen[key] = true
    table.insert(sources, {
        key = key,
        order = #sources + 1,
        link = make_link(text, target, opt.target == "_blank"),
    })
end

local function sources_block()
    if #sources == 0 then
        return pandoc.Para({ pandoc.Str("No sources found.") })
    end
    local items = {}
    for _, s in ipairs(sources) do
        table.insert(items, s)
    end
    if opt.sources_sorted then
        table.sort(items, function(a, b)
            return a.key:lower() < b.key:lower()
        end)
    end
    local list = pandoc.List()
    for _, s in ipairs(items) do
        list:insert({ pandoc.Plain({ s.link }) })
    end
    return pandoc.OrderedList(list)
end

local function custom_style(el)
    local attrs = el.attributes
    return attrs["custom-style"] or attrs["data-custom-style"]
end

----------------------------------------------------------------------------
-- Artifact and standard links
----------------------------------------------------------------------------

local function artifact_name(kind, text)
    if kind == "artifact" then
        return text, text
    elseif kind == "assessment" then
        local name = unit_code .. opt.link_to_artifact_assessment_sep .. text .. opt.link_to_artifact_assessment_suffix
        return name, name
    elseif kind == "review" then
        local name = unit_code .. opt.link_to_artifact_review_sep .. text .. opt.link_to_artifact_review_suffix
        return name, name
    elseif kind == "job" or kind == "resume" then
        local prefix = opt["link_to_artifact_" .. kind .. "_prefix"]
        local prefix_sep = opt["link_to_artifact_" .. kind .. "_prefix_sep"]
        local suffix = opt["link_to_artifact_" .. kind .. "_suffix"]
        local suffix_sep = opt["link_to_artifact_" .. kind .. "_suffix_sep"]
        -- Writers often type the prefix too ("Resume - Dr. Smith"); don't add it twice.
        if prefix ~= "" and text:sub(1, #prefix + #prefix_sep) == prefix .. prefix_sep then
            text = text:sub(#prefix + #prefix_sep + 1)
        end
        local name = text
        if prefix ~= "" then
            name = prefix .. prefix_sep .. name
        end
        if suffix ~= "" then
            name = name .. suffix_sep .. suffix
        end
        return name, text
    end
    return nil
end

local function link_to_artifact(el, kind)
    local original = stringify(el.content)
    if original == "" then
        return el
    end

    -- Word turns hyphens into en dashes; file names use hyphens. Line breaks and non-breaking
    -- spaces inside the link text (common in table cells) count as ordinary spaces.
    original = original:gsub("\194\160", " "):gsub("%s+", " "):match("^%s*(.-)%s*$")
    local text = insert_zero(original):gsub("–", "-")

    local page = ""
    local idx = text:find(" - Page ", 1, true)
    if idx then
        if opt.page then
            page = "#page=" .. text:sub(idx + #" - Page ")
        end
        text = text:sub(1, idx - 1)
    end
    -- Writers often include the extension in the link text; the filter adds it.
    text = text:gsub("%s+$", ""):gsub("%.[Pp][Dd][Ff]$", "")

    local base, sources_text = artifact_name(kind, text)
    if base == nil then
        warn("unknown artifact type (" .. kind .. ")")
        return el
    end
    local file = dashes(base .. ".pdf")

    -- Evidence subfolder for this standard, with the core suffix if it is a core requirement.
    local sub_dir = chapter.sources_sub
    if sub_dir ~= "" and is_core(sub_dir) then
        sub_dir = sub_dir .. opt.standards_core_suffix
    end
    sub_dir = dashes(sub_dir)

    local check_dir = slashes(pandoc.path.normalize(pandoc.path.join({ project_dir, opt.sources_path, sub_dir })))
    local listing = dir_files(check_dir)
    if not listing.ok then
        warn("evidence folder not found (" .. where() .. " - " .. check_dir .. ")")
    elseif not listing.files[file] then
        warn("Evidence file not found (" .. where() .. " - " .. file .. ")")
    end

    local target = evidence_href(sub_dir, file, page)
    local list_text = opt.sources_as_filename and file or sources_text
    add_source(list_text, list_text, target)
    trace("link_to_artifact_style", original .. " -> " .. target)

    return make_link(text, target, opt.target == "_blank" and chapter.heading ~= "")
end

local function link_to_standard(el)
    local text = stringify(el.content):gsub("–", "-")
    -- "Standard 05.4" is shown as "Standard 5.4".
    text = text:gsub("Standard 0", "Standard ")

    local section = ""
    local idx = text:find(" - Section: ", 1, true)
    if idx then
        section = text:sub(idx + #" - Section: "):match("^%s*(.-)%s*$"):lower():gsub(" ", "-")
        text = text:sub(1, idx - 1)
    end

    local name_zero = insert_zero("Standard ", text)
    local id = standard_id(name_zero)
    local anchor = id
    if section ~= "" then
        anchor = id .. "--" .. section
    end

    local target
    if fmt == "html" then
        -- Find the standard's page, which may carry the core requirement suffix.
        local base = dashes(name_zero)
        local suffix = dashes(opt.standards_core_suffix)
        local dir = slashes(pandoc.path.join({ project_dir, opt.standards_path }))
        local files = dir_files(dir).files
        local found = nil
        for _, candidate in ipairs({ base, base .. suffix }) do
            if files[candidate .. ".qmd"] then
                found = candidate
                break
            end
        end
        if found == nil then
            warn("Standard file not found (" .. where() .. " - " .. base .. ")")
            found = base
        end
        local prefix = ""
        if chapter.heading == "" then
            -- Pages outside the standards folder (such as Requirements) link into it.
            prefix = to_root .. "/" .. opt.standards_path .. "/"
            prefix = slashes(pandoc.path.normalize(prefix))
            if not prefix:match("/$") then
                prefix = prefix .. "/"
            end
        end
        target = prefix .. found .. ".html"
        if section ~= "" then
            target = target .. "#" .. anchor
        end
    elseif fmt == "typst" or fmt == "latex" then
        -- One document: link to the heading inside it.
        target = "#" .. anchor
    else
        target = anchor
    end

    trace("link_standard_style", text .. " -> " .. target)
    return make_link(text, target, false)
end

----------------------------------------------------------------------------
-- Filter
----------------------------------------------------------------------------

local function Meta(meta)
    if quarto.doc.is_format("html") then
        fmt = "html"
    elseif quarto.doc.is_format("typst") then
        fmt = "typst"
    elseif quarto.doc.is_format("latex") or quarto.doc.is_format("pdf") then
        fmt = "latex"
    else
        fmt = "other"
    end

    project_dir = quarto.project.directory or pandoc.system.get_working_directory()
    input_dir = pandoc.path.directory(quarto.doc.input_file)

    -- "../" for each folder between the project folder and the input file. Compared as
    -- lower-case with forward slashes, because Windows paths can differ in both.
    local function canon(p)
        return slashes(pandoc.path.normalize(p)):lower():gsub("/$", "")
    end
    local proj, inp = canon(project_dir), canon(input_dir)
    to_root = "."
    if inp ~= proj and starts_with(inp, proj .. "/") then
        local depth = select(2, inp:sub(#proj + 2):gsub("[^/]+", ""))
        to_root = (".."):rep(depth, "/")
    end

    read_options(meta)

    trace_all = (opt.debug_lua == "debug")
    trace_set = {}
    for _, category in ipairs(opt.trace_options) do
        trace_set[category] = true
    end

    load_core_standards()

    -- Pages that are not standards use the file name for their evidence folder.
    chapter.sources_sub = pandoc.path.split_extension(pandoc.path.filename(quarto.doc.input_file))
    if not starts_with(chapter.sources_sub, "Standard") then
        chapter.sources_sub = ""
    end
    return meta
end

local last_level = 0

local function Header(el)
    -- Accessibility: headings must not skip levels (Heading 1 straight to Heading 3).
    -- Screen reader users navigate by heading, and PDF/UA rejects the skip.
    if el.level > last_level + 1 and last_level > 0 then
        warn("Heading level skipped (" .. pandoc.path.filename(quarto.doc.input_file) .. ": \""
            .. stringify(el.content) .. "\" is Heading " .. el.level .. " after Heading " .. last_level
            .. "); shown as Heading " .. (last_level + 1) .. ". Fix the style in Word.")
        el.level = last_level + 1
    end
    last_level = el.level

    if el.level == 1 then
        local text = stringify(el.content)
        if starts_with(text, "Standard ") then
            chapter.heading = text
            chapter.heading_zero = insert_zero("Standard ", text)
            chapter.id = standard_id(chapter.heading_zero)
            chapter.sources_sub = chapter.heading_zero
        else
            chapter.heading = ""
            chapter.heading_zero = ""
            chapter.id = ""
            if fmt ~= "html" then
                chapter.sources_sub = ""
            end
        end
        sources = {}
        sources_seen = {}
        trace("HEADER 1", text .. " (" .. chapter.id .. ")")

        -- LaTeX books only: number the QEP part to match the SACSCOC outline.
        if fmt == "latex" and text == opt.qep_part_content then
            return pandoc.RawBlock("latex",
                "\\setcounter{part}{" .. (opt.qep_part_number - 1) .. "}\n\\part{" .. opt.qep_part_content .. "}")
        end
        return el
    end

    if (el.level == 2 or el.level == 3) and chapter.id ~= "" then
        -- Prefix section ids with the standard so they are unique across the whole report
        -- and match "Standard 3.2 - Section: Narrative" links.
        local id = el.identifier:gsub("%-%d+$", "")
        el.identifier = chapter.id .. "--" .. id
        return el
    end
    return el
end

local function Image(el)
    local src = el.src
    if not src:match("^%a[%w+.-]*:") and not starts_with(src, "/") then
        -- pandoc wrote image paths relative to the project folder ("./images/Standard-01/...").
        -- A leading "/" tells Quarto to resolve them from the project folder in every output.
        src = src:gsub("^%./", "")
        el.src = "/" .. src
    end

    -- Accessibility: Word's alt text arrives as the image description. Quarto uses fig-alt.
    if (el.attributes["fig-alt"] or "") == "" then
        local alt = stringify(el.caption)
        if alt ~= "" then
            el.attributes["fig-alt"] = alt
        elseif el.classes:includes("decorative") then
            el.attributes["fig-alt"] = ""
        else
            warn("Image has no alt text (" .. where() .. " - " .. el.src .. "). Add alt text in Word.")
        end
    end
    return el
end

-- A Word hyperlink (character style "Hyperlink") that points into the evidence store.
local function Link(el)
    local first = el.content[1]
    if not (first and first.tag == "Span" and custom_style(first) == "Hyperlink") then
        return nil
    end

    local target = el.target
    if opt.hyperlink_evidence_path ~= "" then
        local _, stop = target:lower():find(opt.hyperlink_evidence_path:lower(), 1, true)
        if stop then
            target = target:sub(stop + 1)
        else
            warn("Hyperlink evidence path not found in target (" .. where() .. " - " .. stringify(el.content) .. " - " .. target .. ")")
        end
    end
    -- Drop any query string.
    target = target:gsub("[?&].*$", "")
    local name = target:match("([^/]+)$") or target

    local href
    if fmt == "html" then
        href = to_root .. "/" .. opt.sources_path .. "/" .. dashes(target)
    elseif fmt == "typst" or fmt == "latex" then
        href = "./" .. opt.site_path .. "/" .. opt.sources_path .. "/" .. dashes(target)
    else
        href = opt.sources_path .. "/" .. dashes(target)
    end
    href = href:gsub("//+", "/")

    local text = opt.sources_as_filename and name or stringify(el.content)
    text = text:gsub("%.pdf$", "")
    add_source(text, text, href)
    trace("LINK", stringify(el.content) .. " -> " .. href)

    local link = make_link(el.content, href, opt.target == "_blank" and chapter.heading ~= "")
    return link
end

local function Span(el)
    local style = custom_style(el)
    if style == nil then
        return nil
    end

    if style == opt.unitcode_style then
        unit_code = stringify(el.content):gsub("^%[(.*)%]$", "%1")
        return {}
    elseif style == opt.link_to_artifact_style then
        return link_to_artifact(el, "artifact")
    elseif style == opt.link_to_artifact_style .. " - " .. opt.link_to_artifact_assessment_style then
        return link_to_artifact(el, "assessment")
    elseif style == opt.link_to_artifact_style .. " - " .. opt.link_to_artifact_review_style then
        return link_to_artifact(el, "review")
    elseif style == opt.link_to_job_style
        or style == opt.link_to_artifact_style .. " - " .. opt.link_to_artifact_job_prefix then
        return link_to_artifact(el, "job")
    elseif style == opt.link_to_resume_style
        or style == opt.link_to_artifact_style .. " - " .. opt.link_to_artifact_resume_prefix then
        return link_to_artifact(el, "resume")
    elseif style == opt.link_standard_style then
        return link_to_standard(el)
    end
    return nil
end

-- The Sources style marks where the list of evidence goes. It may be a character
-- style (a Span inside a paragraph) or a paragraph style (a Div).
local function split_sources(el)
    local before, after = pandoc.Inlines({}), pandoc.Inlines({})
    local found = false
    for _, inline in ipairs(el.content) do
        if not found and inline.tag == "Span" and custom_style(inline) == opt.sources_style then
            found = true
        elseif found then
            after:insert(inline)
        else
            before:insert(inline)
        end
    end
    if not found then
        return nil
    end
    local blocks = pandoc.Blocks({})
    if stringify(before):match("%S") then
        blocks:insert(pandoc.Para(before))
    end
    blocks:insert(sources_block())
    if stringify(after):match("%S") then
        blocks:insert(pandoc.Para(after))
    end
    return blocks, false
end

local function Div(el)
    if custom_style(el) == opt.sources_style then
        return sources_block(), false
    end
    return nil
end

-- Checked and unchecked boxes from Word forms.
local boxes = {
    ["☒"] = "Checked box",
    ["☑"] = "Checked box",
    ["☐"] = "Unchecked box",
}

local function Str(el)
    if fmt ~= "html" or not el.text:find("[☒☑☐]") then
        return nil
    end
    local out = pandoc.Inlines({})
    local rest = el.text
    while rest ~= "" do
        local s, e, box = nil, nil, nil
        for glyph, _ in pairs(boxes) do
            local gs, ge = rest:find(glyph, 1, true)
            if gs and (s == nil or gs < s) then
                s, e, box = gs, ge, glyph
            end
        end
        if s == nil then
            out:insert(pandoc.Str(rest))
            break
        end
        if s > 1 then
            out:insert(pandoc.Str(rest:sub(1, s - 1)))
        end
        out:insert(pandoc.Span(box, pandoc.Attr("", {}, { role = "img", ["aria-label"] = boxes[box] })))
        rest = rest:sub(e + 1)
    end
    -- false: do not walk into the new spans, or this would wrap the boxes forever.
    return out, false
end

-- In the single-document PDF, a link to a standard that is not in the report (common in
-- a response report, which covers only the cited standards) has no target, and Typst
-- stops with an error. Turn those links into plain text and say so.
local function drop_dangling_links(doc)
    if fmt ~= "typst" and fmt ~= "latex" then
        return nil
    end
    local ids = {}
    local function note(el)
        if el.identifier and el.identifier ~= "" then
            ids[el.identifier] = true
        end
    end
    doc:walk({ Header = note, Div = note, Span = note, Figure = note, Table = note, CodeBlock = note })
    return doc:walk({
        Link = function(link)
            local id = link.target:match("^#(.+)$")
            if id and not ids[id] then
                warn("Link to " .. stringify(link.content) .. " (#" .. id .. ") left as plain text: that section is not in this report")
                return link.content
            end
        end,
    })
end

-- In the single-document PDF, each standard sits under its part ("Part 3. Institutional
-- Assessment of Compliance"), so ConvertFrom-Docx-To-Md.ps1 wraps each standard in a
-- "shift-headings" div. Move those headings down one level (Standard 1 becomes Heading 2,
-- Judgment Heading 3, and so on) so the PDF's structure, contents, and bookmarks nest
-- correctly. Second-level headings outside the standards are kept out of the contents,
-- which lists parts and standards. The Word files and the website are not affected.
local function shift_section_headings(doc)
    if fmt ~= "typst" and fmt ~= "latex" then
        return nil
    end
    local function is_shift(div)
        return div.classes:includes("shift-headings")
    end
    doc = doc:walk({
        traverse = "topdown",
        Div = function(div)
            if is_shift(div) then
                return div, false
            end
        end,
        Header = function(h)
            if h.level >= 2 and not h.classes:includes("unlisted") then
                h.classes:insert("unlisted")
                return h
            end
        end,
    })
    return doc:walk({
        Div = function(div)
            if is_shift(div) then
                return div:walk({
                    Header = function(h)
                        h.level = h.level + 1
                        return h
                    end,
                }).content
            end
        end,
    })
end

local function finish_document(doc)
    doc = drop_dangling_links(doc) or doc
    return shift_section_headings(doc) or doc
end

return {
    { Meta = Meta },
    {
        traverse = "topdown",
        Header = Header,
        Para = split_sources,
        Plain = split_sources,
        Div = Div,
        Span = Span,
        Link = Link,
        Image = Image,
        Str = Str,
    },
    { Pandoc = finish_document },
}
