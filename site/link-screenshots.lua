function Figure(figure)
    return figure:walk {
        Image = function(image)
            if image.src:match("^images/") then
                return pandoc.Link({ image }, image.src, "", pandoc.Attr("", { "screenshot" }))
            end
        end,
    }
end
