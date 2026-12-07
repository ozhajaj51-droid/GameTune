# GameTune - ספריית משחקים
# Id, Name, Genre, Exe, Demand (1=קל .. 3=כבד), Profile, SteamFolder, Paths, Palette

$GameLibrary = @(
@{ Id='cs2'; Name='Counter-Strike 2'; Genre='FPS'; Exe='cs2.exe'; Demand=1; Profile='competitive'; SteamFolder='Counter-Strike Global Offensive'; Palette=0
   Paths=@("${env:ProgramFiles(x86)}\Steam\steamapps\common\Counter-Strike Global Offensive\game\bin\win64\cs2.exe") }
@{ Id='valorant'; Name='Valorant'; Genre='FPS'; Exe='VALORANT-Win64-Shipping.exe'; Demand=1; Profile='competitive'; Palette=1
   Paths=@('C:\Riot Games\VALORANT\live\ShooterGame\Binaries\Win64\VALORANT-Win64-Shipping.exe') }
@{ Id='lol'; Name='League of Legends'; Genre='MOBA'; Exe='League of Legends.exe'; Demand=1; Profile='moba'; Palette=2
   Paths=@('C:\Riot Games\League of Legends\Game\League of Legends.exe') }
@{ Id='dota2'; Name='Dota 2'; Genre='MOBA'; Exe='dota2.exe'; Demand=1; Profile='moba'; SteamFolder='dota 2 beta'; Palette=3 }
@{ Id='fortnite'; Name='Fortnite'; Genre='Battle Royale'; Exe='FortniteClient-Win64-Shipping.exe'; Demand=2; Profile='br'; Palette=4
   Paths=@("$env:ProgramFiles\Epic Games\Fortnite\FortniteGame\Binaries\Win64\FortniteClient-Win64-Shipping.exe") }
@{ Id='apex'; Name='Apex Legends'; Genre='Battle Royale'; Exe='r5apex.exe'; Demand=2; Profile='br'; SteamFolder='Apex Legends'; Palette=5 }
@{ Id='pubg'; Name='PUBG: Battlegrounds'; Genre='Battle Royale'; Exe='TslGame.exe'; Demand=2; Profile='br'; SteamFolder='PUBG'; Palette=6 }
@{ Id='warzone'; Name='Call of Duty: Warzone'; Genre='Battle Royale'; Exe='cod.exe'; Demand=3; Profile='br'; Palette=7
   Paths=@('C:\Program Files (x86)\Call of Duty\_retail_\cod.exe') }
@{ Id='overwatch'; Name='Overwatch 2'; Genre='FPS'; Exe='Overwatch.exe'; Demand=2; Profile='competitive'; Palette=8
   Paths=@('C:\Program Files (x86)\Overwatch\_retail_\Overwatch.exe') }
@{ Id='r6'; Name='Rainbow Six Siege'; Genre='FPS'; Exe='RainbowSix.exe'; Demand=2; Profile='competitive'; Palette=9
   Paths=@("${env:ProgramFiles(x86)}\Ubisoft\Ubisoft Game Launcher\games\Tom Clancy's Rainbow Six Siege\RainbowSix.exe") }
@{ Id='tarkov'; Name='Escape from Tarkov'; Genre='FPS'; Exe='EscapeFromTarkov.exe'; Demand=3; Profile='competitive'; Palette=2
   Paths=@('C:\Battlestate Games\EFT\EscapeFromTarkov.exe') }
@{ Id='gtav'; Name='GTA V'; Genre='ארגז חול'; Exe='GTA5.exe'; Demand=2; Profile='aaa'; SteamFolder='Grand Theft Auto V'; Palette=3 }
@{ Id='rdr2'; Name='Red Dead Redemption 2'; Genre='ארגז חול'; Exe='RDR2.exe'; Demand=3; Profile='aaa'; SteamFolder='Red Dead Redemption 2'; Palette=4 }
@{ Id='cyberpunk'; Name='Cyberpunk 2077'; Genre='RPG'; Exe='Cyberpunk2077.exe'; Demand=3; Profile='aaa'; SteamFolder='Cyberpunk 2077'; Palette=5 }
@{ Id='eldenring'; Name='Elden Ring'; Genre='RPG'; Exe='eldenring.exe'; Demand=2; Profile='aaa'; SteamFolder='ELDEN RING'; Palette=6 }
@{ Id='bg3'; Name="Baldur's Gate 3"; Genre='RPG'; Exe='bg3.exe'; Demand=3; Profile='aaa'; SteamFolder='Baldurs Gate 3'; Palette=7 }
@{ Id='witcher3'; Name='The Witcher 3'; Genre='RPG'; Exe='witcher3.exe'; Demand=2; Profile='aaa'; SteamFolder='The Witcher 3'; Palette=8 }
@{ Id='hogwarts'; Name='Hogwarts Legacy'; Genre='RPG'; Exe='HogwartsLegacy.exe'; Demand=3; Profile='aaa'; SteamFolder='Hogwarts Legacy'; Palette=9 }
@{ Id='starfield'; Name='Starfield'; Genre='RPG'; Exe='Starfield.exe'; Demand=3; Profile='aaa'; SteamFolder='Starfield'; Palette=0 }
@{ Id='diablo4'; Name='Diablo IV'; Genre='RPG'; Exe='Diablo IV.exe'; Demand=2; Profile='aaa'; Palette=1
   Paths=@("${env:ProgramFiles(x86)}\Diablo IV\Diablo IV.exe") }
@{ Id='rust'; Name='Rust'; Genre='הישרדות'; Exe='RustClient.exe'; Demand=3; Profile='survival'; SteamFolder='Rust'; Palette=2 }
@{ Id='rocketleague'; Name='Rocket League'; Genre='ספורט'; Exe='RocketLeague.exe'; Demand=1; Profile='racing'; SteamFolder='rocketleague'; Palette=3 }
@{ Id='forza5'; Name='Forza Horizon 5'; Genre='מירוצים'; Exe='ForzaHorizon5.exe'; Demand=3; Profile='racing'; SteamFolder='ForzaHorizon5'; Palette=4 }
@{ Id='fc25'; Name='EA Sports FC 25'; Genre='ספורט'; Exe='FC25.exe'; Demand=2; Profile='racing'; Palette=5
   Paths=@("$env:ProgramFiles\EA Games\FC 25\FC25.exe") }
@{ Id='wow'; Name='World of Warcraft'; Genre='MMO'; Exe='Wow.exe'; Demand=2; Profile='mmo'; Palette=6
   Paths=@("${env:ProgramFiles(x86)}\World of Warcraft\_retail_\Wow.exe") }
@{ Id='genshin'; Name='Genshin Impact'; Genre='RPG'; Exe='GenshinImpact.exe'; Demand=2; Profile='aaa'; Palette=7
   Paths=@("$env:ProgramFiles\Genshin Impact\Genshin Impact Game\GenshinImpact.exe") }
@{ Id='roblox'; Name='Roblox'; Genre='ארגז חול'; Exe='RobloxPlayerBeta.exe'; Demand=1; Profile='casual'; Palette=8
   Paths=@("$env:LOCALAPPDATA\Roblox\Versions\*\RobloxPlayerBeta.exe") }
@{ Id='minecraft'; Name='Minecraft'; Genre='ארגז חול'; Exe='javaw.exe'; Demand=1; Profile='casual'; Palette=9 }
@{ Id='amongus'; Name='Among Us'; Genre='קזואל'; Exe='Among Us.exe'; Demand=1; Profile='casual'; SteamFolder='Among Us'; Palette=0 }
@{ Id='stardew'; Name='Stardew Valley'; Genre='קזואל'; Exe='Stardew Valley.exe'; Demand=1; Profile='casual'; SteamFolder='Stardew Valley'; Palette=1 }
@{ Id='terraria'; Name='Terraria'; Genre='קזואל'; Exe='Terraria.exe'; Demand=1; Profile='casual'; SteamFolder='Terraria'; Palette=2 }
@{ Id='totalwar'; Name='Total War: Warhammer III'; Genre='אסטרטגיה'; Exe='Warhammer3.exe'; Demand=3; Profile='aaa'; SteamFolder='Total War WARHAMMER III'; Palette=3 }
)
