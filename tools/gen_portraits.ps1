# 批量生成棋子皮肤立绘（Pollinations.ai 免费文生图）
# 用法：powershell -ExecutionPolicy Bypass -File tools\gen_portraits.ps1
# 全部 30 棋子 x 2 皮肤；已存在的文件自动跳过；失败自动重试 2 次。
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$root = "d:\repo\Hexbound\assets\portraits"

$styles = @{
    chibi = "Cute Q-version chibi cartoon style, big head, bold clean outlines, vibrant colors, soft cel shading. Plain dark navy background, character fills most of frame. Game avatar icon, bust shot centered, no text, no watermark."
    ink   = "Traditional Chinese ink painting style (sumi-e), expressive brush strokes, monochrome black ink with subtle color wash, rice paper texture background, bold silhouette. Game avatar icon, bust shot centered, no text, no watermark."
}

# 每棋子一条设定描述（两套皮肤共用），seed：chibi=base，ink=base+100
$units = @(
    # 铁铸军团（钢蓝）
    @{ id = "iron_rivet_guard"; seed = 41; desc = "A stout dwarven guardian in heavy riveted steel-blue plate armor, holding a huge tower shield covered in rivets, braided beard, determined expression." },
    @{ id = "iron_forge_gunner"; seed = 42; desc = "A scrappy goggled gunner girl with soot-smudged cheeks, steel-blue workshop jacket, shouldering a long steampunk armor-piercing rifle with glowing orange furnace core." },
    @{ id = "iron_spine_smith"; seed = 43; desc = "A kind burly blacksmith engineer with a mechanical spine brace on his back, steel-blue apron, holding a glowing forge hammer, a hexagonal energy shield hologram floating by his palm." },
    @{ id = "iron_hammer_commander"; seed = 44; desc = "A mighty armored war commander with a huge two-handed thunder warhammer over his shoulder, steel-blue heavy plate with gold trim, stern expression, short grey beard." },
    @{ id = "iron_zero_colossus"; seed = 45; desc = "A colossal ancient steel golem robot covered in rivets, glowing blue magnetic energy core in chest, single glowing eye visor, massive shoulders." },
    # 野性部落（大地绿棕，兽性图腾）
    @{ id = "wild_tusk_scout"; seed = 61; desc = "A feral orc-like scout with sharp tusks, mossy green skin, leather and bone tribal armor, crouching with twin jagged daggers, hungry predatory grin." },
    @{ id = "wild_beast_tamer"; seed = 62; desc = "A wild plains beast tamer woman with face paint and feather-bone necklace, earthy brown leather outfit, a small fanged beast cub perched on her shoulder, holding a whip." },
    @{ id = "wild_rift_brawler"; seed = 63; desc = "A hulking tribal brawler with cracked stone-like fists, earthy green-brown war paint over muscular body, roaring, ground cracking beneath his knuckles." },
    @{ id = "wild_swiftwing_hunter"; seed = 64; desc = "A swift elven hunter with hawk feathers in hair, green-brown tribal leather armor, drawing a great recurve bow with three glowing arrows nocked at once." },
    @{ id = "wild_thunderhorn_king"; seed = 65; desc = "A majestic beast king: a giant bull-like creature with huge lightning-charged horns, storm sparks crackling, tribal totem armor plates, thundercloud mane." },
    # 星辰盟约（紫蓝星空）
    @{ id = "star_sand_apprentice"; seed = 71; desc = "A young hooded apprentice mage with sparkling violet star-sand swirling around open palms, deep purple-blue robe with constellation patterns, wide curious eyes." },
    @{ id = "star_orbit_adept"; seed = 72; desc = "A serene attendant mage with small glowing orbs orbiting around her like planets, violet-blue robes with golden orbit rings, holding an astrolabe." },
    @{ id = "star_halo_judge"; seed = 73; desc = "A stately armored judge with a large glowing halo ring floating behind his head, violet-blue ceremonial plate armor, holding a radiant gavel-staff, calm authority." },
    @{ id = "star_sky_navigator"; seed = 74; desc = "A confident sky navigator with a telescope-rifle, star-chart cape flowing, violet-blue uniform with golden compass emblems, aiming toward constellations." },
    @{ id = "star_astral_observer"; seed = 75; desc = "A mysterious astral sage floating with a giant all-seeing eye rune above the palm, deep violet cosmic robe full of stars, galaxy swirling in the hood's shadow." },
    # 烬焰同盟（炽红橙）
    @{ id = "ember_flame_gunner"; seed = 81; desc = "A hot-blooded gunner with twin overheating flame pistols, red-orange leather jacket with ember scars, smoke rising from gun barrels, fiery grin." },
    @{ id = "ember_blade_dancer"; seed = 82; desc = "An elegant blade dancer mid-spin with two curved flaming swords leaving fire trails, red-orange silk battle dress, hair like flowing flame." },
    @{ id = "ember_cinder_medic"; seed = 83; desc = "A gentle field medic with a warm ember lantern staff, red-orange healer robes with white trim, floating sparks of healing warmth around her hands." },
    @{ id = "ember_heartfire_cannon"; seed = 84; desc = "A stocky artillery gunner carrying a huge molten-core shoulder cannon, red-orange heat-proof armor with glowing vents, magma glow from the barrel." },
    @{ id = "ember_inferno_legionmaster"; seed = 85; desc = "A fearsome legion commander wreathed in inferno flames, black and red-orange heavy armor with dragon motifs, giant flaming greatsword resting on shoulder." },
    # 潮汐契约（青蓝海洋）
    @{ id = "tide_sprout_healer"; seed = 91; desc = "A gentle water healer girl with a sprouting coral staff, teal-aqua flowing robes, droplets and tiny glowing fish floating around her, soft smile." },
    @{ id = "tide_mist_guard"; seed = 92; desc = "A sturdy harbor guard in teal scale armor with a big round shield shaped like a wave, sea mist swirling around, calm and steadfast." },
    @{ id = "tide_song_priest"; seed = 93; desc = "A mystic tide priestess singing with a glowing conch shell, teal-blue ceremonial robes with pearl ornaments, a rising wave forming behind her." },
    @{ id = "tide_deep_sentinel"; seed = 94; desc = "A heavy deep-sea sentinel in dark teal crustacean-like armor with bioluminescent glow lines, holding a massive anchor mace, barnacle details." },
    @{ id = "tide_leviathan_spear"; seed = 95; desc = "A leviathan knight rider holding a huge whalebone lance crackling with tidal energy, teal-silver armor with fin crests, sea spray around." },
    # 暗夜剧团（暗紫黑，戏剧假面）
    @{ id = "night_shadow_knife"; seed = 101; desc = "A sleek shadow assassin in dark purple-black hood with a silver theater half-mask, twin short blades dripping shadow wisps, melting into darkness." },
    @{ id = "night_thread_hunter"; seed = 102; desc = "A cunning huntress holding a crossbow with glowing crimson thread attached to a bolt, dark purple leather outfit with stage-curtain cape, one eye glowing." },
    @{ id = "night_dusk_warden"; seed = 103; desc = "A solemn masked warden in dark purple-black plate armor with a full opera mask, shadowy chains linking from his shield to protect allies." },
    @{ id = "night_pattern_executioner"; seed = 104; desc = "A menacing executioner covered in glowing dark rune tattoos, purple-black assassin garb, holding a great curved execution blade, cold stare." },
    @{ id = "night_faceless_king"; seed = 105; desc = "An imposing faceless king in regal purple-black robes and jagged crown, his face a smooth blank mirror mask reflecting starlight, shadow tendrils as cape." }
)

$fail = 0
foreach ($skin in @("chibi", "ink")) {
    $dir = Join-Path $root $skin
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    foreach ($u in $units) {
        $out = Join-Path $dir "$($u.id).png"
        if (Test-Path $out) { Write-Host "SKIP  $skin/$($u.id)"; continue }
        $seed = if ($skin -eq "ink") { $u.seed + 100 } else { $u.seed }
        $prompt = [uri]::EscapeDataString("$($u.desc) $($styles[$skin])")
        $url = "https://image.pollinations.ai/prompt/$prompt`?width=768&height=768&nologo=true&seed=$seed"
        $done = $false
        for ($try = 1; $try -le 3 -and -not $done; $try++) {
            try {
                Invoke-WebRequest -Uri $url -OutFile $out -TimeoutSec 180
                $len = (Get-Item $out).Length
                if ($len -gt 10000) { Write-Host "OK    $skin/$($u.id) ($len bytes)"; $done = $true }
                else { Remove-Item $out -ErrorAction SilentlyContinue; Write-Host "RETRY $skin/$($u.id) too small" }
            } catch {
                Write-Host "RETRY $skin/$($u.id) try$try : $($_.Exception.Message)"
                Start-Sleep -Seconds 5
            }
        }
        if (-not $done) { $fail++; Write-Host "FAIL  $skin/$($u.id)" }
        Start-Sleep -Seconds 2
    }
}
Write-Host "DONE failures=$fail"
