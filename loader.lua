-- Stable mobile entry point. Updates are fetched each time this is executed.
-- NO CONFIG NEEDED: mobile/Arceus X defaults apply automatically.
-- Optional webhook: UNCOMMENT these two lines (remove the leading --) and
-- replace the URL with your Discord webhook URL.
-- getgenv().GBWebhook = "https://discord.com/api/webhooks/ID/TOKEN"
-- getgenv().GBWebhookInterval = 60 -- seconds, minimum 60
-- Optional: getgenv().GBMobileLowMode = false -- disable ultra-low mode
local env = (type(getgenv) == 'function' and getgenv()) or _G
if env.GBMobileLowMode == nil then env.GBMobileLowMode = true end
loadstring(game:HttpGet('https://raw.githubusercontent.com/andycode1/blackpowder-android/main/endless%20runner.lua'))()
