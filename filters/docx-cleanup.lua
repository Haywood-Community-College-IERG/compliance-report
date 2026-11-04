--[[
docx-cleanup.lua: pandoc filter used by ConvertFrom-Docx-To-Md.ps1 while converting
Word documents to Markdown (not during rendering).

Word figures with captions carry paragraph styles ("Captioned Figure", "Image Caption")
that Markdown cannot express, so pandoc would write them as raw HTML. Raw HTML is
dropped from the PDF and its image paths are not adjusted, so the image would be lost.
Removing those two styles lets pandoc write an ordinary Markdown image with its alt text.
]]

local function unwrap_divs(blocks)
    return blocks:walk({
        Div = function(div)
            return div.content
        end,
    })
end

function Figure(fig)
    fig.attributes["custom-style"] = nil
    fig.caption.long = unwrap_divs(fig.caption.long)
    return fig
end
