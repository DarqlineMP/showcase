-- "2 d 5 h", "5 h 20 min", "12 min" or "40 s" for a span in seconds, for the screens.
return function(seconds)
    local days, hours, minutes = seconds // 86400, seconds % 86400 // 3600, seconds % 3600 // 60
    if days > 0 then
        return string.format("%d d %d h", days, hours)
    elseif hours > 0 then
        return string.format("%d h %d min", hours, minutes)
    elseif seconds >= 60 then
        return string.format("%d min", (seconds + 59) // 60)
    end
    return string.format("%d s", math.max(1, seconds))
end
