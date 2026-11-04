--[[
pdfpages shortcode: put every page of a PDF (such as the scanned signature page)
into the report.

  {{< pdfpages Signatures.pdf alt="Signature page attesting to integrity, signed by the CEO" >}}

Options:
  alt    Required for an accessible PDF. Describe what the pages show; " (page N of M)" is added.
  pages  Number of pages. Counted from the file when left out.
  title  Link text in HTML. Default: "View the signed document (PDF)".

Typst: each PDF page becomes a full-page image with alt text. Typst cannot place a PDF
inside a PDF/UA document, so the pages are first turned into PNG files (in images/pdfpages)
with Typst's own PNG export. They are made again whenever the PDF is newer.
LaTeX: \includepdf (needs the pdfpages package).
HTML and other formats: a link to the PDF.
]]

local function warn(msg)
    quarto.log.warning("pdfpages: " .. msg)
end

local function arg(kwargs, name)
    local v = kwargs[name]
    if v == nil then
        return ""
    end
    return pandoc.utils.stringify(v)
end

-- Count pages without a PDF library. Most scanned PDFs list each page as "/Type /Page".
-- PDFs that compress their object tables hide this, so allow pages= to override.
local function count_pages(path)
    local fh = io.open(path, "rb")
    if fh == nil then
        return nil
    end
    local data = fh:read("a")
    fh:close()

    local n = 0
    for _ in data:gmatch("/Type%s*/Page[^s%w]") do
        n = n + 1
    end
    if n > 0 then
        return n
    end
    local max = 0
    for count in data:gmatch("/Type%s*/Pages.-/Count%s+(%d+)") do
        max = math.max(max, tonumber(count))
    end
    if max > 0 then
        return max
    end
    return nil
end

local function mtime(path)
    local ok, info = pcall(pandoc.system.times, path)
    if ok and info then
        return info.modification
    end
    return nil
end

-- Turn each page of the PDF into images/pdfpages/<name>-page-N.png using Typst's PNG export
-- (run through "quarto typst"). Returns the list of PNG paths relative to the project folder.
local function rasterize(project_dir, file, pages)
    local stem = pandoc.path.split_extension(pandoc.path.filename(file))
    local out_dir = "images/pdfpages"
    local out_abs = pandoc.path.join({ project_dir, out_dir })
    pandoc.system.make_directory(out_abs, true)

    local pngs = {}
    local stale = false
    local pdf_time = mtime(pandoc.path.join({ project_dir, file }))
    for p = 1, pages do
        local rel = out_dir .. "/" .. stem .. "-page-" .. p .. ".png"
        table.insert(pngs, rel)
        local png_time = mtime(pandoc.path.join({ project_dir, rel }))
        if png_time == nil or (pdf_time and png_time < pdf_time) then
            stale = true
        end
    end
    if not stale then
        return pngs
    end

    -- The .typ file sits in the project folder so the PDF path resolves the same way.
    local typ_name = "_pdfpages-" .. stem .. ".typ"
    local typ_abs = pandoc.path.join({ project_dir, typ_name })
    local fh = io.open(typ_abs, "w")
    fh:write("#set page(width: auto, height: auto, margin: 0pt)\n")
    fh:write("#for p in range(1, " .. (pages + 1) .. ") { image(" .. string.format("%q", file:gsub("\\", "/"))
        .. ", page: p); if p < " .. pages .. " { pagebreak() } }\n")
    fh:close()

    local ok, err = pcall(pandoc.pipe, "quarto", {
        "typst", "compile", "--root", project_dir, typ_abs,
        pandoc.path.join({ out_abs, stem .. "-page-{p}.png" }), "--ppi", "200",
    }, "")
    os.remove(typ_abs)
    if not ok then
        warn("could not turn " .. file .. " into images (" .. tostring(err) .. "). If the page count is wrong, add pages=N")
        return nil
    end
    return pngs
end

local function typst_string(s)
    return '"' .. s:gsub("\\", "\\\\"):gsub('"', '\\"') .. '"'
end

return {
    ["pdfpages"] = function(args, kwargs)
        local file = pandoc.utils.stringify(args[1] or "")
        if file == "" then
            file = arg(kwargs, "file")
        end
        if file == "" then
            warn("no PDF file given")
            return pandoc.Null()
        end

        local alt = arg(kwargs, "alt")
        local title = arg(kwargs, "title")
        if title == "" then
            title = "View the signed document (PDF)"
        end

        local project_dir = quarto.project.directory or pandoc.system.get_working_directory()
        local path = pandoc.path.join({ project_dir, file })
        local exists = io.open(path, "rb")
        if exists then
            exists:close()
        else
            warn("file not found (" .. path .. ")")
        end

        if quarto.doc.is_format("typst") then
            if alt == "" then
                warn("no alt text for " .. file .. "; the PDF will not meet PDF/UA. Add alt=\"...\"")
            end
            local pages = tonumber(arg(kwargs, "pages")) or (exists and count_pages(path)) or 1
            if arg(kwargs, "pages") == "" and exists and count_pages(path) == nil then
                warn("could not count the pages in " .. file .. "; showing page 1 only. Add pages=N")
            end
            local pngs = exists and rasterize(project_dir, file, pages) or nil
            if pngs == nil then
                return pandoc.Para({ pandoc.Str("[" .. file .. " could not be included.]") })
            end
            local lines = {}
            for p, png in ipairs(pngs) do
                local page_alt = alt
                if pages > 1 then
                    page_alt = alt .. " (page " .. p .. " of " .. pages .. ")"
                end
                table.insert(lines,
                    "#page(margin: 0.5in)[#align(center + horizon, image(" .. typst_string(png)
                    .. ", width: 100%, height: 100%, fit: \"contain\", alt: "
                    .. typst_string(page_alt) .. "))]")
            end
            return pandoc.RawBlock("typst", table.concat(lines, "\n"))
        elseif quarto.doc.is_format("latex") then
            return pandoc.RawBlock("latex", "\\includepdf[pages=-]{" .. file .. "}")
        end

        return pandoc.Para({
            pandoc.Link(title, file, "", pandoc.Attr("", {}, { target = "_blank", rel = "noopener" })),
        })
    end,
}
