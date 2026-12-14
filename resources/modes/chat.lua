-- Chat by world: a line reaches the players in the sender's virtual world, so a fight, a gang house and the city each
-- talk among themselves. The default broadcast is refused.
dlmp.add_event_handler("player_chat", dlmp.root, function(player, text)
    local world = player:virtual_world()
    local recipients = {}
    for _, other in ipairs(dlmp.players()) do
        if other:virtual_world() == world then
            recipients[#recipients + 1] = other
        end
    end
    player:send_chat(recipients, text)
    return false
end)
