-- Stable mobile entry point. Updates are fetched each time this is executed.
-- Optional settings ABOVE the loadstring in your executor:
-- getgenv().GBWebhook = "YOUR_DISCORD_WEBHOOK_URL"
-- getgenv().GBWebhookInterval = 3600 -- seconds, minimum 60
-- getgenv().GBMobileLowMode = true -- automatic mobile detection; false opts out
loadstring(game:HttpGet('https://raw.githubusercontent.com/andycode1/blackpowder-android/main/endless%20runner.lua'))()
