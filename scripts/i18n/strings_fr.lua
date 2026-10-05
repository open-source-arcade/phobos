-- GENERATED FILE -- do not edit by hand.
-- Regenerate with: lua tools/build_locales.lua
-- Source: strings_en.lua (English) + locales/<code>.lua (overrides).

return {
	combo_tracker = {
		DAMAGE_PREFIX = "Damage: ",
		HITS_PREFIX = "Hits: "
	},
	cps2_hitboxes = {
		DEBUG_GOT_BOXES = "Got boxes...",
		DEBUG_HITBOX_RIGHT = "Hitbox right",
		DEBUG_HURTBOX_LEFT = "hurtbox left",
		DEBUG_P2_HURTBOX = "P2 hurtbox",
		DEBUG_UNSUPPORTED_GAME = "unsupported game: ",
		DISTANCE_PREFIX = "Distance: "
	},
	framedata = {
		DEBUG_DISABLING_FRAMESKIP = "* disabling frameskip",
		DEBUG_DISABLING_PROJ_SLOWDOWN = "* disabling projectile slowdown",
		HEADER = "startup	atkrecov.	hitstun	fr.adv.	hitfreeze",
		NOT_PREPARED_PREFIX = "not prepared for ",
		NOT_PREPARED_SUFFIX = " frame data"
	},
	game_scale = {
		FIT_TO_WINDOW = "fit to window",
		FIT_TO_WINDOW_CLAMPED = "fit to window (no whole multiple fits)"
	},
	guard_cancel = {
		DEBUG_ONE_FRAME_SPECIAL_COUNTER = "running one frame special counter",
		DEBUG_ONE_FRAME_SPECIAL_REV = "running one frame special rev",
		DEBUG_QUEUE_CA_SUFFIX = " - queue ca",
		NO_FREQUENCY_SET = "Aucune action de garde exécutée. Aucune fréquence définie"
	},
	gui_register = {
		CONTROLS_HELP = "Open Input --> Map Game Inputs --> Hotkey Lua 1 et assigne-la au bouton de menu\
Volume Up pour enregistrer le mannequin    Volume Down pour lire \
Hotkey Lua 4 pour revenir au CSS à tout moment",
		SELECTED_STAGE_PREFIX = "Décor choisi: "
	},
	health_and_meter = {
		RED_DMG_PREFIX = "Dégâts rouges : ",
		TOTAL_DMG_PREFIX = "Dégâts totaux: ",
		WHITE_DMG_PREFIX = "Dégâts blancs : "
	},
	hud = {
		ATK_DASH_GAP_HEADER = "Écart\
ATK\
au\
Dash",
		CONTROLLING_P1 = "Contrôle: 1P",
		CONTROLLING_P2 = "Contrôle: 2P",
		DASH_ATK_EVENT_FORMAT = "%dF %dT",
		DASH_ATK_HEADER = "Dash\
ATK",
		DASH_INTERVAL_HEADER = "Int.\
entre\
Dash",
		DASH_LENGTH_HEADER = "Durée\
Dash",
		FRAME_GAP_HEADER = "Écart de frames",
		IAD_HEIGHT_AVG_PREFIX = "Hauteur IAD. Moy:",
		JUMP_IN_FRAMES_PREFIX = "Frames de saut: ",
		PAUSED = ": En pause",
		PB_COUNT_PREFIX = "Compte PB: ",
		PB_FAIL_PREFIX = "Ratés: ",
		PB_PASS_PREFIX = "Réussis: ",
		PB_TOTAL_PREFIX = "Total: ",
		PLAYING = ": Lecture",
		RECORDING = ": Enregistrement",
		RECORDING_WHILE_PLAYING = ": Enregistrement pendant lecture",
		SHORT_HOPS_PREFIX = "Short hops: ",
		SHORT_HOPS_ZERO = "Short hops: 0",
		SHORT_HOP_FROWNY = ":(",
		SHORT_HOP_SMILEY = ":)",
		SLOT_PREFIX = "Emplacement ",
		TRI_DIST_PREFIX = "Dist. Tri: ",
		UBK_BOTH = "Les deux",
		UBK_CROUCHING = "Accroupi",
		UBK_NONE = "PAS D'UBK",
		UBK_STANDING = "Debout",
		X_DIST_PREFIX = "Dist. X: ",
		Y_DIST_PREFIX = "Dist. Y: "
	},
	input_display = {
		DEBUG_BUTTON_SUFFIX = "-button",
		DEBUG_GENERIC = "Generic inp disp",
		DEBUG_GENERIC_PREFIX = "Generic input display: ",
		DEBUG_NO_JOYSTICK = ", no joystick",
		DEBUG_PLAYER_SUFFIX = "-player, ",
		DEBUG_UNABLE_TO_OPEN_PREFIX = "Warning: unable to open '",
		DEBUG_UNABLE_TO_OPEN_SUFFIX = "'"
	},
	macro = {
		CANCELED_PLAYBACK_PREFIX = "Canceled playback on frame ",
		CONVERTED_PREFIX = "Converted ",
		DEFAULT_LONGLINE = "Using default longline: 60",
		DEFAULT_LONGPRESS = "Using default longpress: 10",
		DEFAULT_LONGWAIT = "Using default longwait: 4",
		DESYNC_WARNING = "With this emulator, loading a save during a macro will cause desync.",
		ERROR_UNABLE_TO_OPEN_PREFIX = "Error: unable to open '",
		ERR_MACRO_MISMATCH_PREFIX = "Error: loaded macro does not match current macro on frame ",
		ERR_NO_MACRO_DATA = "Error: loaded state has no macro data",
		FOR_PLAYBACK = "for playback.",
		FOR_RECORDING = "for recording.",
		FRAMES_PAREN_SUFFIX = " frames)",
		FRAMES_TO = "frames to",
		FRAMES_WORD = "frames.",
		GENERIC_BUTTON_SUFFIX = "-button",
		GENERIC_JOYSTICK_MID = " joystick, ",
		GENERIC_MODULE_PREFIX = "generic module: ",
		GENERIC_NO = "no",
		GENERIC_NO_STICK_OR_BUTTONS = "generic module: found neither stick nor buttons",
		GENERIC_PLAYER_SUFFIX = "-player, ",
		GENERIC_WAY = "-way",
		INCREMENTAL_WAIT_MID = "; incremental wait: ",
		IN_INCREMENTAL_WAIT_MODE = " in incremental wait mode",
		IN_LOOP_MODE = " in loop mode",
		LOADED_FROM_SLOT = "Loaded from slot",
		LOOP_MODE_PREFIX = "Loop mode: ",
		MACRO_FINISHED = "Macro finished playing.",
		MACRO_PLAYING_PREFIX = "macro playing: ",
		MACRO_RECORDING_PREFIX = "macro recording: ",
		NOW_PLAYING_PREFIX = "Now playing ",
		NO_HOTKEY_DEFINED = "* No hotkey defined ",
		NO_SLOTS_SELECTED = "No slots selected for random playback",
		OFF = "off",
		ON = "on",
		OPEN_PAREN = " (",
		PAUSE_MODE_PREFIX = "Pause after playback mode: ",
		PERIOD = ".",
		PRESS_MID = "' ",
		PRESS_PREFIX = "* Press '",
		QUOTE_SUFFIX = "'",
		RECORDED_PREFIX = "Recorded",
		RESAVE_HINT = "Resave this savestate with the script running and idle to avoid problems.",
		RESUMED_FROM_FRAME_PREFIX = "Resumed from frame ",
		SAVED_PROGRESS = "Saved progress to slot",
		SAVESTATE_NO_FRAMECOUNT_PREFIX = "Savestate ",
		SAVESTATE_NO_FRAMECOUNT_SUFFIX = " has no framecount data. This macro may not play correctly!",
		STARTED_RECORDING = "Started recording.",
		STOPPED_AT_WAIT_PREFIX = "Stopped at wait duration = ",
		STOPPED_LOOPING_PREFIX = "Stopped looping playback on frame ",
		STOPPED_NO_INPUT_PREFIX = "Stopped recording: No input was entered in",
		STOPPED_ZERO_FRAMES = "Stopped recording after zero frames.",
		SYMBOL_COMMAND_HEADER = "Symbol:	Command:",
		TO_MID = " to ",
		TO_TOGGLE_LOOP = "to toggle loop mode or adjust wait incrementation.",
		TO_TOGGLE_PAUSE = "to toggle pause after playback.",
		WAIT_CONSTANT = " (constant)",
		WAIT_DECREASING = " (decreasing)",
		WAIT_INCREASING = " (increasing)",
		WARN_FRAME_MID = ", frame ",
		WARN_LINE_PREFIX = "Warning (line ",
		WARN_LINE_SUFFIX = "):",
		WARN_PREFIX = "Warning:",
		WARN_RESERVED_MAPPED_MID = "' is mapped to '",
		WARN_RESERVED_MAPPED_PREFIX = "Warning: the reserved character '",
		WARN_RESERVED_MAPPED_SUFFIX = "'.",
		WARN_RESERVED_PART_MID = "' is part of the '",
		WARN_RESERVED_PART_SUFFIX = "' symbol.",
		WARN_SYMBOL_MID = "' ('",
		WARN_SYMBOL_PREFIX = "Warning: symbol for '",
		WARN_SYMBOL_SUFFIX = "') should be a single character.",
		WARN_UNABLE_TO_OPEN_PREFIX = "Warning: unable to open '",
		WHILE_PLAYING_FRAME = "while playing frame",
		WHILE_RECORDING_FRAME = "while recording frame"
	},
	menu = {
		categories = {
			DISPLAY = "Affichage",
			ETC = "Divers",
			GAUGE = "Jauges",
			MARGINS = "Marges",
			MATCHUP = "Matchup",
			PLAYER = "Joueur",
			RECORDING = "Enregistrement",
			TEST_MENU = "Menu de test",
			VIDEO = "Vidéo"
		},
		choices = {
			ANAK_PROJECTILE = {
				"None",
				"Bulleta St.Hk",
				"Bulleta Missile",
				"Demitri Chaos Flare",
				"Morrigan Soul Fist",
				"Morrigan Air Soul Fist",
				"Anakaris Curse",
				"Aulbath Sonic Wave",
				"Lei-Lei Anki Oh",
				"Lillith Soul Flash",
				"Jedah Dio Sega"
			},
			COUNTER_ATTACK_BUTTON = {
				"None",
				"LP",
				"LK",
				"MP",
				"MK",
				"HP",
				"HK",
				"MP+HP",
				"MK+HK",
				"LP+LK",
				"MP+MK",
				"HP+HK"
			},
			COUNTER_ATTACK_STICK = {
				"none",
				"up",
				"up-back",
				"down-back",
				"up-forward",
				"down-forward",
				"QCF",
				"QCB",
				"HCF",
				"HCB",
				"DPF",
				"DPB",
				"360",
				"720",
				"back dash",
				"back dash cancel",
				"forward dash",
				"forward dash cancel",
				"Character Specific"
			},
			DUMMY_NEUTRAL = {
				"Aucune",
				"Bas-arrière",
				"Bas",
				"Bas-avant",
				"Arrière",
				"Avant",
				"Haut-arrière",
				"Haut",
				"Haut-avant"
			},
			GC_BUTTON = {
				"Aucun",
				"Poing",
				"Pied",
				"Trois poings",
				"Trois pieds"
			},
			GUARD = {
				"Aucune",
				"Garde debout",
				"Auto-garde",
				"Garde totale"
			},
			GUARD_ACTION_TYPE = {
				"Aucune",
				"Guard Cancel",
				"Push Block",
				"Reversal - Par personnage",
				"Reversal - Enregistrement",
				"Reversal - Spécifié",
				"Contre - Par personnage",
				"Contre - Spécifié",
				"Contre - Enregistrement",
				"Enregistrement de PB"
			},
			INPUT_EVENT_TYPE = {
				"Aucun",
				"Guard Cancel",
				"Push Block"
			},
			LANGUAGE = {
				"English",
				"Japanese",
				"Spanish",
				"Portuguese",
				"French"
			},
			MARGIN_PLACE = {
				"Par défaut",
				"Gauche",
				"Droite",
				"Haut",
				"Bas",
				"Désactivé"
			},
			MARGIN_SHRINK = {
				"Par défaut",
				"Peut réduire le jeu",
				"Ne jamais réduire le jeu"
			},
			MARGIN_THICK = {
				"Par défaut",
				"60 px",
				"90 px",
				"120 px",
				"160 px",
				"200 px",
				"240 px",
				"300 px",
				"Auto (selon le contenu)"
			},
			MIN_PB_INPUTS = {
				"Normal",
				"4",
				"5",
				"6"
			},
			PERCENT_5 = {
				"Aucun",
				"25%",
				"50%",
				"75%",
				"100%"
			},
			PUSH_BLOCK_TYPE = {
				"Aucun",
				"Tout faible (6 frames)",
				"Tout moyen (6 frames)",
				"Tout fort (6 frames)",
				"Croissant (LP,LK,MP,MK,HP,HK)",
				"Décroissant (HP,HK,MP,MK,LP,LK)"
			},
			RECORDING_SLOT = {
				"Dernier enregistrement",
				"Emplacement 1",
				"Emplacement 2",
				"Emplacement 3",
				"Emplacement 4",
				"Emplacement 5"
			},
			REVERSAL_STRENGTH = {
				"Faible",
				"Moyen",
				"Fort",
				"ES"
			},
			ROLL_DIRECTION = {
				"Aucune",
				"Vers",
				"Loin",
				"Aléatoire (tout)",
				"Aléatoire (gauche/droite seulement)"
			},
			SHOW_PUSHBOX_DISTANCE = {
				"Désactivé",
				"X seulement",
				"X,Y,Triangle"
			},
			TEST_BATS_PER_GAME = {
				"Game Default",
				"1",
				"2",
				"3",
				"4"
			},
			TEST_DAMAGE_LEVEL = {
				"Game Default",
				"1",
				"2",
				"3",
				"4"
			},
			TEST_DIFFICULTY = {
				"Game Default",
				"1",
				"2",
				"3",
				"4",
				"5",
				"6",
				"7",
				"8"
			},
			TEST_ON_OFF = {
				"Game Default",
				"Off",
				"On"
			},
			VIDEO_HIDE = {
				"Par défaut",
				"Masqué"
			}
		},
		descriptions = {
			ANAK_PROJECTILE_DESC = "Choisis quel projectile Anakaris a mangé",
			ATTACK_DASH_GAP_TRAINER_DESC = "Affiche les frames entre la récupération d'une attaque.\
et le début d'un dash.\
Affiché sous Dash ATK CNCL dans l'interface.",
			BGM_ON_DESC = "Reviens au CSS en basculant ou la musique restera un peu basse (hotkey lua 4)",
			BISHAMON_UBK_TRAINER_DESC = "Superpose sur 2P si tu es à distance imblocable accroupi ou debout\
 pour Karame Dama ou Bricks",
			COMBO_COUNTER_DESC = "Shows a running hit count + damage total while a combo is in progress.\
Known limitation: can't yet tell a real hit from a blocked chip-damage string, so a blocked string may count as hits.",
			COUNTER_ATTACK_BUTTON_DESC = "En général la force du coup utilisé\
Si la direction est aucune, sert de contre-attaque",
			COUNTER_ATTACK_STICK_DESC = "Le mouvement à saisir lors d'un reversal ou d'un contre. Note qu'ils\
sont effectués manuellement après la fenêtre de reversal, c'est-à-dire que\
la direction part x frames après le frame parfait, où x est le nombre\
d'entrées nécessaires; en général préfère les spéciaux 1f par personnage",
			DAMAGE_CALC_DESC = "Affiche un calcul des dégâts.\
Les calculs sont refaits à chaque coup porté",
			DASH_ATTACK_CANCEL_TRAINER_DESC = "Affiche les frames entre le début d'un dash.\
et le début d'une attaque\
Affiché sous GAP BTW ATK Dash dans l'interface.",
			DASH_INTERVAL_TRAINER_DESC = "Affiche combien de frames séparent deux dashes\
Vert c'est mieux! Rouge c'est moins bien!",
			DASH_TIME_TRAINER_DESC = "Affiche combien de frames tu as dashé.\
Avec Sasquatch, les petites têtes indiquent la réussite du short hop.\
Vert c'est mieux! Rouge c'est moins bien!",
			DISPLAY_HITBOXES_DESC = "Affiche les hitboxes de 1P et 2P",
			DUMMY_NEUTRAL_DESC = "Le mannequin maintiendra cette direction.",
			ENABLE_SLOT_DESC = "Active cet emplacement pour l'enregistrement aléatoire",
			FRAME_DATA_DESC = "Affiche un détail des données de frames. \
Note que c'est soumis au frameskip du turbo 3\
De plus FBNEO est souvent décalé d'un ou deux frames :(\
Si ça t'intéresse, la version MAME-RR est précise.",
			FRAME_TRAP_TRAINER_DESC = "Affiche l'écart en frames entre.\
les coups touchés ou bloqués sur 2P",
			GAME_SPEED_DESC = "Change la vitesse du jeu\
0 = normale, 1-3 = turbo 1-3",
			GC_BUTTON_DESC_LIST = {
				"Choisis un bouton de GC"
			},
			GC_DELAY_DESC = "En général cette option retarde l'action de garde.\
Utilise-la pour un GC ou un PB plus tardif\
ou pour créer des situations saut+bouton ou dash+bouton",
			GC_FREQ_DESC = "Utilise-la pour rendre aléatoire l'exécution de l'action de garde",
			GC_TRAINER_DESC = "Cette option affiche la fenêtre de GC dans le visualiseur d'entrées.\
Le GC vert apparaît quand la fenêtre commence,\
et rouge quand il est effectué ou qu'elle se termine.",
			GUARD_ACTION_TYPE_DEFAULT_DESC = "Utilise ceci pour configurer diverses contre-attaques.",
			GUARD_ACTION_TYPE_DESC_LIST = {
				"Aucune action de garde ne sera effectuée",
				"Le mannequin saisira un guard cancel manuellement.\
Tu peux le retarder avec l'option de délai pour des GC plus tardifs\
Tu peux aussi fixer la fréquence pour qu'il soit effectué au hasard",
				"Le mannequin saisira un push block manuellement.\
Tu peux choisir le type, rappelle-toi que les L/M/H garantis font 12 frames au total.\
Tu peux le retarder avec l'option de délai pour des PB plus tardifs\
Tu peux aussi fixer la fréquence pour qu'il soit effectué au hasard",
				"Spécifie un coup spécial par personnage.\
à effectuer après que le mannequin a été touché, a bloqué ou s'est relevé",
				"Un enregistrement sera joué après que l'adversaire a gardé, a été touché ou s'est relevé.\
L'enregistrement se règle dans l'onglet 'Recording'.\
Il peut être spécifié ou aléatoire\
Pour les notes de timing lis les notes de 'True Reversal'",
				"Spécifie une entrée à effectuer après que le mannequin a été touché, a bloqué ou s'est relevé.\
Pour les notes de timing lis les notes de 'True Reversal'",
				"Spécifie une action à effectuer après que le mannequin a bloqué.\
Pour les notes de timing lis les notes de 'True Reversal'",
				"Un enregistrement sera joué après que l'adversaire a fini de garder.\
L'enregistrement se règle dans l'onglet 'Recording'.\
Il peut être spécifié ou aléatoire\
Pour les notes de timing lis les notes de 'True Reversal'",
				"UTILISE-LE À TES RISQUES ET PÉRILS (ÉCHOUE SOUVENT)\
Spécifie un coup spécial par personnage.\
à effectuer après que le mannequin a fini de bloquer",
				"Jouer un enregistrement après le pushblock"
			},
			GUARD_DESC = "L'auto-garde bloquera tout, y compris les setups imblocables.\
Garde fera toucher arrière au mannequin pendant un frame pour le mettre en proxy block.\
Ne fonctionne pas avec tous les coups actuellement.",
			HUD_DESC = "Affiche les valeurs de vie et de jauge",
			HUD_HIDE_P1_FRAME_DESC = "Hide P1 Bar Surround on its own -- 3 sprite entries at +0x10 of the HUD list.\
three stacked pieces, tiles 0490/04A0/04B0, X -96/-64/-48, Y -16/0/+16. WHAT IT DEPICTS IS [OPEN] -- photograph it.\
This writes the game's own HUD sprite list, not the emulator's layer mask -- there is no renderer-side mask that hides the HUD without the fighters.\
Game Default puts the entry back on the next frame.",
			HUD_HIDE_P1_GAUGE_DESC = "Hide P1 Life Bar on its own -- 9 sprite entries at +0x60 of the HUD list.\
the gauge itself: nine 16-pixel pieces at Y -9, tiles chosen per depletion by 0x0893FA. REBUILT EVERY FRAME.\
This writes the game's own HUD sprite list, not the emulator's layer mask -- there is no renderer-side mask that hides the HUD without the fighters.\
Game Default puts the entry back on the next frame.",
			HUD_HIDE_P1_NAME_DESC = "Hide P1 Name Plate on its own -- 1 sprite entries at +0x00 of the HUD list.\
tile from the per-character table at ROM 0x089884, attr 0x112A, X -56, Y -8. Rebuilt only when a character changes.\
This writes the game's own HUD sprite list, not the emulator's layer mask -- there is no renderer-side mask that hides the HUD without the fighters.\
Game Default puts the entry back on the next frame.",
			HUD_HIDE_P1_OUTER_DESC = "Hide P1 Outer Pair on its own -- 2 sprite entries at +0x40 of the HUD list.\
tiles 0610/0698 at X -200, Y -11/-27. [OPEN] what it depicts.\
This writes the game's own HUD sprite list, not the emulator's layer mask -- there is no renderer-side mask that hides the HUD without the fighters.\
Game Default puts the entry back on the next frame.",
			HUD_HIDE_P2_FRAME_DESC = "Hide P2 Bar Surround on its own -- 3 sprite entries at +0x28 of the HUD list.\
the mirror of P1 Bar Surround (attribute flip bit 0x20 clear), X 0/0/0. WHAT IT DEPICTS IS [OPEN].\
This writes the game's own HUD sprite list, not the emulator's layer mask -- there is no renderer-side mask that hides the HUD without the fighters.\
Game Default puts the entry back on the next frame.",
			HUD_HIDE_P2_GAUGE_DESC = "Hide P2 Life Bar on its own -- 9 sprite entries at +0xA8 of the HUD list.\
the mirror of P1 Life Bar. REBUILT EVERY FRAME.\
This writes the game's own HUD sprite list, not the emulator's layer mask -- there is no renderer-side mask that hides the HUD without the fighters.\
Game Default puts the entry back on the next frame.",
			HUD_HIDE_P2_NAME_DESC = "Hide P2 Name Plate on its own -- 1 sprite entries at +0x08 of the HUD list.\
same, mirrored: attr 0x1110, X +24, Y -8.\
This writes the game's own HUD sprite list, not the emulator's layer mask -- there is no renderer-side mask that hides the HUD without the fighters.\
Game Default puts the entry back on the next frame.",
			HUD_HIDE_P2_OUTER_DESC = "Hide P2 Outer Pair on its own -- 2 sprite entries at +0x50 of the HUD list.\
the mirror, X +24/+72. [OPEN] what it depicts.\
This writes the game's own HUD sprite list, not the emulator's layer mask -- there is no renderer-side mask that hides the HUD without the fighters.\
Game Default puts the entry back on the next frame.",
			IAD_TRAINER_DESC = "Cette option affiche la HAUTEUR de tes derniers air dashes.\
Vert c'est mieux! Rouge c'est moins bien!",
			INFINITE_DF_DESC = "Le minuteur de dark force restera à une valeur.\
Désactive-le pour terminer!",
			INFINITE_TIME_DESC = "Freezes the round timer so the match never times out.",
			INSTANT_METER_REFILL_DESC = "Keeps this player's super meter pinned at max every frame.",
			JUMP_IN_TRAINER_DESC = "Affiche l'écart en frames entre le moment où 2P est touché et l'atterrissage de ton personnage",
			LANGUAGE_DESC = "Sélectionne la langue de l'interface.\
Prend effet après le rechargement du script Lua.",
			LEI_LEI_STUN_ITEM_DESC = "Lei-Lei lancera toujours un objet d'étourdissement",
			LILITH_GPS_DESC = "Choisis quel Gloomy Puppet Show Lilith effectuera.\
0 = aléatoire",
			LOOPED_PLAYBACK_DESC = "L'emplacement de lecture sera joué quand l'enregistrement actuel se termine\
Cela fonctionne avec les emplacements de lecture aléatoire activés ci-dessous\
ainsi qu'avec les actions de garde",
			MARGIN_INPUTS_P1_DESC = "Dans quelle marge s'affichent les entrées de 1P.\
Par défaut met 1P à gauche et 2P à droite.\
Désactivé masque la colonne et rend l'espace au jeu.\
Mettre les deux joueurs du même côté est refusé, avec un avertissement dans cette marge: il ne choisit jamais un gagnant.",
			MARGIN_INPUTS_P2_DESC = "Dans quelle marge s'affichent les entrées de 2P.\
Par défaut met 1P à gauche et 2P à droite.\
Désactivé masque la colonne et rend l'espace au jeu.\
Mettre les deux joueurs du même côté est refusé, avec un avertissement dans cette marge: il ne choisit jamais un gagnant.",
			MARGIN_LEGEND_DESC = "Dans quelle marge s'affiche la légende des phases: la clé des couleurs de la barre de frames.\
Par défaut, la bande du bas.\
Elle était dessinée par-dessus l'aire de jeu, où elle devait être petite; dans une bande elle ne cache rien.",
			MARGIN_SHRINK_DESC = "Si une marge peut réduire l'image du jeu pour faire de la place.\
Par défaut (et Peut réduire le jeu) l'autorise: les bandes noires gratuites sont dépensées d'abord, et au-delà le jeu rétrécit.\
Ne jamais réduire le jeu garde l'image à sa taille, donc les marges n'obtiennent que les bandes que le format d'image gaspillait déjà; sur une fenêtre proche de la forme du jeu cela peut vouloir dire aucune marge, et elles le diront.",
			MARGIN_THICK_DESC = "Épaisseur demandée par cette marge.\
Par défaut est une largeur FIXE pour une colonne d'entrées: le même nombre quoi que tu appuies et quel que soit le mode du visualiseur, donc l'image du jeu ne change jamais de taille sous tes pieds. Pour une bande, Par défaut s'ajuste à ce qui y a été publié.\
Auto ajuste la colonne à son contenu: plus étroite, mais elle bouge.\
Une marge dépense d'abord les bandes noires (elles sont gratuites) et ne prend de la place au jeu qu'ensuite.\
Un côté trop étroit pour dire quelque chose de vrai est supprimé entièrement plutôt que dessiné à moitié, et une épaisseur qui n'a pas pu être respectée affiche \"narrowed\".",
			MATCHUP_GO_DESC = "Return to character select and load the matchup above.\
The cursors are driven automatically.",
			MATCHUP_P1_DESC = "Character P1 will play in the next matchup",
			MATCHUP_P2_DESC = "Character P2 will play in the next matchup",
			MAX_LIFE_DESC = "La vie maximale, 288 correspond à deux barres",
			MIN_PB_INPUTS_DESC = "Fixe le nombre minimum d'entrées pour obtenir un tech hit (pushblock).\
Normal = 3 entrées, comme d'habitude",
			MOVELIST_DESC = "Affiche une liste des coups par personnage",
			P2_BLOCK_CHANCE_DESC = "Rendre la garde aléatoire",
			P2_REVERSAL_LIST_DESC = "Ce sont des reversals 1f déclenchés par des hacks de code. Les entrées ne sont pas effectuées.\
Attention! Par exemple, les choppes ne peuvent pas se faire avec les faibles\
EX doit se faire avec la valeur ES",
			P2_REVERSAL_LIST_INITIAL_DESC_LIST = {
				"Utilise un reversal héhé"
			},
			P2_REVERSAL_STRENGTH_DESC = "La force du reversal,\
Utilise les valeurs normales du jeu (p.ex. EX pour les coups EX)",
			PB_COUNTER_DESC = "Cette option enregistre combien de boutons de PB ont été détectés pendant la fenêtre de pushblock",
			PB_STATS_DESC = "Affiche tes tentatives de pushblock réussies, ratées et totales.\
 Désactiver puis réactiver cette fonction remet les données à 0",
			PB_TYPE_DESC_LIST = {
				"Aucun push block ne sera effectué",
				"Un Push block faible sera saisi.\
 Prend 12 frames p.ex.: (lp, aucune entrée) x 6 ",
				"Un Push block moyen sera saisi.\
Prend 12 frames p.ex.: (mp, aucune entrée) x 6 ",
				"Un Push block fort sera saisi.\
Prend 12 frames p.ex.: (hp, aucune entrée) x 6 ",
				"Un push block croissant sera saisi.\
Prend 6 frames",
				"Un push block décroissant sera saisi.\
Prend 6 frames"
			},
			PUSHBOX_AXIS_DESC = "Affiche le centre X du pushbox",
			PUSHBOX_DISTANCE_DESC = "Donne une représentation numérique / visuelle des distances entre personnages",
			RANDOM_PLAYBACK_DESC = "Peut s'utiliser de deux façons:\
 1) Fichier de lecture aléatoire en reversal\
 2) En mode boucle, un fichier aléatoire sera \
    joué quand l'enregistrement actuel se termine",
			RECORDING_GUI_DESC = "Affiche l'état d'enregistrement actuel",
			RECORDING_SLOT_DESC = "Choisis un emplacement de lecture/enregistrement\
Il sera écrasé par la lecture aléatoire",
			REFILL_TIMER_DESC = "Ce minuteur contrôle quand la barre de vie se rechargera.\
Cela se produit ce nombre de secondes après avoir été touché",
			ROLL_DIRECTION_DESC = "Détermine dans quelle direction le mannequin roulera en tombant",
			SHORT_HOP_COUNTER_DESC = "Affiche combien de short hops tu as.\
enchaînés avec Sasquatch",
			TECH_THROWS_DESC = "Le mannequin fera un tech des choppes à ce %.",
			TEST_AUTO_GUARD_SELECT_DESC = "Permet de choisir l'auto-garde à la sélection des personnages.\
S'applique à la PROCHAINE sélection de personnage, là où le jeu le lit.",
			TEST_BATS_PER_GAME_DESC = "Bats par partie du menu de test de la borne.\
S'applique au PROCHAIN COMBAT, pour la même raison que la Difficulté.",
			TEST_DAMAGE_LEVEL_DESC = "Niveau de dégâts du menu de test de la borne.\
S'applique au prochain coup: le jeu lit cet octet au calcul des dégâts.",
			TEST_DIFFICULTY_DESC = "Difficulté du menu de test de la borne.\
S'applique au PROCHAIN COMBAT: le jeu la copie dans son octet de travail au démarrage.",
			TEST_Y_FLIP_DESC = "Retourne l'écran verticalement (réglage de l'axe Y du moniteur).\
S'applique immédiatement.",
			TRUE_REVERSAL_DESC = "Activer ceci utilise un reversal exact\
En vitesse turbo un reversal exact d'1 frame n'est possible que 75% du temps,\
Par manque de granularité de l'implémentation LUA de FBNeo, d'autres\
actions de reversal partent 1-2 frames après le reversal le plus tôt possible",
			USE_CHARACTER_SPECIFIC_SLOTS_DESC = "Activer ceci utilise des emplacements d'enregistrement/lecture par personnage 2P\
Sinon des emplacements non spécifiques au personnage sont utilisés",
			USE_RECORDING_SAVESTATE_DESC = "BETA! EXPÉRIMENTAL! (Mais ça marche!)\
Crée un savestate à l'appui sur enregistrer, et le charge avant la lecture.\
Utilise-le pour l'entraînement sensible au timing. TRÈS UTILE!!!!",
			VIDEO_HIDE_BACKGROUND_DESC = "Masque le décor (les trois couches de scrolling).\
Les combattants et les barres de vie restent: ce sont des sprites.\
C'est seulement un réglage d'image: ça ne touche pas la mémoire du jeu, donc ce n'est pas enregistré dans un savestate et ça n'affecte pas les replays.\
\"Par défaut\" rend exactement ce qu'il y avait.",
			VIDEO_HIDE_BAND0_DESC = "Sprite priority band 0 of nSpriteEnable.\
Measured 2026-08-07: no VSAV object draws in this band. The switch is real and it reaches the renderer -- the picture just does not change, because there is nothing in here to hide.\
Band 7 is the one that carries every object.\
Game Default puts back exactly what was there.",
			VIDEO_HIDE_BAND1_DESC = "Sprite priority band 1 of nSpriteEnable.\
Measured 2026-08-07: no VSAV object draws in this band. The switch is real and it reaches the renderer -- the picture just does not change, because there is nothing in here to hide.\
Band 7 is the one that carries every object.\
Game Default puts back exactly what was there.",
			VIDEO_HIDE_BAND2_DESC = "Sprite priority band 2 of nSpriteEnable.\
Measured 2026-08-07: no VSAV object draws in this band. The switch is real and it reaches the renderer -- the picture just does not change, because there is nothing in here to hide.\
Band 7 is the one that carries every object.\
Game Default puts back exactly what was there.",
			VIDEO_HIDE_BAND3_DESC = "Sprite priority band 3 of nSpriteEnable.\
Measured 2026-08-07: no VSAV object draws in this band. The switch is real and it reaches the renderer -- the picture just does not change, because there is nothing in here to hide.\
Band 7 is the one that carries every object.\
Game Default puts back exactly what was there.",
			VIDEO_HIDE_BAND4_DESC = "Sprite priority band 4 of nSpriteEnable.\
Measured 2026-08-07: no VSAV object draws in this band. The switch is real and it reaches the renderer -- the picture just does not change, because there is nothing in here to hide.\
Band 7 is the one that carries every object.\
Game Default puts back exactly what was there.",
			VIDEO_HIDE_BAND5_DESC = "Sprite priority band 5 of nSpriteEnable.\
Measured 2026-08-07: no VSAV object draws in this band. The switch is real and it reaches the renderer -- the picture just does not change, because there is nothing in here to hide.\
Band 7 is the one that carries every object.\
Game Default puts back exactly what was there.",
			VIDEO_HIDE_BAND6_DESC = "Sprite priority band 6 of nSpriteEnable.\
Measured 2026-08-07: no VSAV object draws in this band. The switch is real and it reaches the renderer -- the picture just does not change, because there is nothing in here to hide.\
Band 7 is the one that carries every object.\
Game Default puts back exactly what was there.",
			VIDEO_HIDE_BAND7_DESC = "Sprite priority band 7 of nSpriteEnable.\
Measured 2026-08-07: every VSAV object draws in this band, so hiding it gives the same picture as Hide Fighters + HUD.\
Unlike the layer bits, nSpriteEnable is NOT reset by a game load -- Game Default or Show Everything is the way back.\
Game Default puts back exactly what was there.",
			VIDEO_HIDE_SCROLL1_DESC = "Hide this scroll layer on its own -- nBurnLayer bit 1.\
Hide Background covers all three at once; the two compose, and a layer comes back when the last row asking for it does.\
Game Default puts back exactly what was there.",
			VIDEO_HIDE_SCROLL2_DESC = "Hide this scroll layer on its own -- nBurnLayer bit 2.\
Hide Background covers all three at once; the two compose, and a layer comes back when the last row asking for it does.\
Game Default puts back exactly what was there.",
			VIDEO_HIDE_SCROLL3_DESC = "Hide this scroll layer on its own -- nBurnLayer bit 3.\
Hide Background covers all three at once; the two compose, and a layer comes back when the last row asking for it does.\
Game Default puts back exactly what was there.",
			VIDEO_HIDE_SPRITES_DESC = "Masque tout le plan des sprites: emporte les COMBATTANTS en plus du HUD.\
Il n'y a pas d'option pour masquer seulement le HUD: mesuré le 2026-08-06, tous les objets de VSAV sont dans une seule bande de priorité matérielle, donc rien ne peut séparer les barres de vie des personnages.\
Utile pour voir un décor seul.\
\"Par défaut\" rend exactement ce qu'il y avait.",
			VIDEO_SHOW_EVERYTHING_DESC = "Put every row in this category back to Game Default, in one press.\
The way out of a black screen: the menu is drawn by the script, not by the emulated hardware, so it is still here however much is hidden.\
Restores through the same path Game Default uses -- exactly the bits this menu cleared, and nothing else."
		},
		labels = {
			ANAK_PROJECTILE = "Projectile d'Anakaris",
			ATTACK_DASH_GAP_TRAINER = "Afficher l'écart attaque-dash",
			BGM_ON = "Musique activée",
			BISHAMON_UBK_TRAINER = "Afficher l'entraîneur UBK de Bishamon",
			COMBO_COUNTER = "Show Combo Counter",
			COUNTER_ATTACK_BUTTON = "Bouton de Reversal/Contre",
			COUNTER_ATTACK_STICK = "Direction de Reversal/Contre",
			CURSE_TIMER = "Afficher le minuteur de malédiction",
			DAMAGE_CALC = "Afficher le calcul des dégâts",
			DASH_ATTACK_CANCEL_TRAINER = "Afficher l'annulation dash-attaque",
			DASH_INTERVAL_TRAINER = "Afficher l'intervalle entre dashes",
			DASH_TIME_TRAINER = "Afficher la durée du dash",
			DISPLAY_HITBOXES = "Afficher les hitboxes",
			DUMMY_NEUTRAL = "Posture",
			ENABLE_SLOT_1 = "Activer l'emplacement 1",
			ENABLE_SLOT_2 = "Activer l'emplacement 2",
			ENABLE_SLOT_3 = "Activer l'emplacement 3",
			ENABLE_SLOT_4 = "Activer l'emplacement 4",
			ENABLE_SLOT_5 = "Activer l'emplacement 5",
			FRAME_DATA = "Données de frames",
			FRAME_TRAP_TRAINER = "Afficher l'entraîneur de frame trap",
			GAME_SPEED = "Vitesse du jeu",
			GC_BUTTON = "Bouton de Guard Cancel",
			GC_DELAY = "Délai de GC/PB/annulation de dash",
			GC_FREQ = "Fréquence d'action de garde",
			GC_TRAINER = "Afficher l'entraîneur de GC",
			GUARD = "Garde",
			GUARD_ACTION_TYPE = "Type d'action de garde",
			HUD = "HUD",
			HUD_HIDE_P1_FRAME = "P1 Bar Surround",
			HUD_HIDE_P1_GAUGE = "P1 Life Bar",
			HUD_HIDE_P1_NAME = "P1 Name Plate",
			HUD_HIDE_P1_OUTER = "P1 Outer Pair",
			HUD_HIDE_P2_FRAME = "P2 Bar Surround",
			HUD_HIDE_P2_GAUGE = "P2 Life Bar",
			HUD_HIDE_P2_NAME = "P2 Name Plate",
			HUD_HIDE_P2_OUTER = "P2 Outer Pair",
			IAD_TRAINER = "Afficher l'entraîneur d'IAD",
			INFINITE_TIME = "Infinite Round Timer",
			INVULN_TIMER = "Afficher le minuteur d'invulnérabilité",
			JUMP_IN_TRAINER = "Afficher l'entraîneur de saut",
			LANGUAGE = "Langue",
			LEI_LEI_STUN_ITEM = "Lei-Lei lance toujours un objet",
			LILITH_GPS = "Gloomy Puppet Show",
			LOOPED_PLAYBACK = "Lecture en boucle",
			MARGIN_INPUTS_P1 = "Visualiseur d'entrées 1P",
			MARGIN_INPUTS_P2 = "Visualiseur d'entrées 2P",
			MARGIN_LEGEND = "Légende des phases",
			MARGIN_SHRINK = "Le jeu peut être réduit",
			MARGIN_THICK_BOTTOM = "Taille de la marge basse",
			MARGIN_THICK_LEFT = "Taille de la marge gauche",
			MARGIN_THICK_RIGHT = "Taille de la marge droite",
			MARGIN_THICK_TOP = "Taille de la marge haute",
			MASH_TIMER = "Afficher le minuteur de mash",
			MATCHUP_GO = "Load This Matchup",
			MATCHUP_P1 = "P1 Character",
			MATCHUP_P2 = "P2 Character",
			MIN_PB_INPUTS = "Entrées min. de PB",
			MOVELIST = "Liste des coups",
			MOVE_STRENGTH_TESTING = "Test: bug de recul de PB ",
			P1_INFINITE_DF = "Dark Force infini 1P",
			P1_INSTANT_METER_REFILL = "P1 Instant Meter Refill",
			P1_MAX_LIFE = "Vie max. 1P",
			P1_REFILL_TIMER = "Minuteur de recharge 1P (s)",
			P1_REVERSAL_LIST = "Liste de Reversal 1P",
			P2_BLOCK_CHANCE = "% de garde aléatoire 2P",
			P2_INFINITE_DF = "Dark Force infini 2P",
			P2_INSTANT_METER_REFILL = "P2 Instant Meter Refill",
			P2_MAX_LIFE = "Vie max. 2P",
			P2_REFILL_TIMER = "Minuteur de recharge 2P (s)",
			P2_REVERSAL_LIST = "Liste de Reversal 2P",
			P2_REVERSAL_LIST_INITIAL = "Reversals par personnage 2P",
			P2_REVERSAL_STRENGTH = "Force",
			PB_COUNTER = "Afficher le compteur de Push Block",
			PB_PUSHBACK_TIMER = "Afficher le minuteur de recul de PB",
			PB_STATS = "Afficher les stats de PB",
			PB_TIMER = "Afficher le minuteur de Push Block",
			PB_TYPE = "Type de Push Block",
			PROJECTILE_COUNT_LIMITER_TESTING = "Test: limite de projectiles ",
			PURSUIT_INDICATOR = "Afficher l'indicateur de poursuite",
			PUSHBOX_AXIS = "Afficher le centre X du pushbox",
			PUSHBOX_DISTANCE = "Afficher la distance de pushbox",
			RANDOM_PLAYBACK = "Emplacement d'enregistrement aléatoire",
			RECORDING_GUI = "Interface d'enregistrement",
			RECORDING_SLOT = "Emplacement d'enregistrement",
			REVERSAL_STRENGTH = "Force du Reversal",
			ROLL_DIRECTION = "Relevé",
			SHORT_HOP_COUNTER = "Afficher le compteur de short hop",
			TECH_THROWS = "Tech des choppes",
			TEST_AUTO_GUARD_SELECT = "Choix libre de l'auto-garde",
			TEST_BATS_PER_GAME = "Bats par partie",
			TEST_DAMAGE_LEVEL = "Niveau de dégâts",
			TEST_DIFFICULTY = "Difficulté",
			TEST_Y_FLIP = "Retourner l'écran verticalement",
			THROW_INVULN_TIMER = "Afficher le minuteur d'invuln. aux choppes",
			TRUE_REVERSAL = "Reversal exact",
			USE_CHARACTER_SPECIFIC_SLOTS = "Emplacements par personnage",
			USE_RECORDING_SAVESTATE = "Savestate à l'enregistrement",
			VIDEO_HIDE_BACKGROUND = "Masquer le décor",
			VIDEO_HIDE_BAND0 = "Band 0 (empty)",
			VIDEO_HIDE_BAND1 = "Band 1 (empty)",
			VIDEO_HIDE_BAND2 = "Band 2 (empty)",
			VIDEO_HIDE_BAND3 = "Band 3 (empty)",
			VIDEO_HIDE_BAND4 = "Band 4 (empty)",
			VIDEO_HIDE_BAND5 = "Band 5 (empty)",
			VIDEO_HIDE_BAND6 = "Band 6 (empty)",
			VIDEO_HIDE_BAND7 = "Band 7 (all objects)",
			VIDEO_HIDE_SCROLL1 = "Scroll 1",
			VIDEO_HIDE_SCROLL2 = "Scroll 2",
			VIDEO_HIDE_SCROLL3 = "Scroll 3",
			VIDEO_HIDE_SPRITES = "Masquer combattants + HUD",
			VIDEO_SHOW_EVERYTHING = "Show Everything"
		},
		widget = {
			BUTTON_VALIDATE_LEGEND = "LP: Confirmer",
			NO = "non",
			RESET_DEFAULT_LEGEND = "MP: Réinitialiser",
			TEXTFIELD_EDIT_LEGEND = "LP/Droite: Suiv.   MP/Gauche: Préc.   LK: Quitter",
			TEXTFIELD_IDLE_LEGEND = "LP: Modifier   MP: Réinitialiser",
			YES = "oui"
		}
	},
	raw_state_service = {
		BUTTON_NAMES = {
			"LP ",
			"MP ",
			"HP ",
			"LK ",
			"MK ",
			"HK "
		},
		INPUT_LOG_FORMAT = "cycle %d; frame %d (tick %d): %d %s",
		STATE_BEGIN = "begin",
		STATE_END = "end",
		TIMESTAMP_FORMAT = "cycle %d; frame %d (tick %d):"
	},
	tech_hit_inputs = {
		TECH_HIT = "TECH HIT"
	},
	timers = {
		CURSE_LABEL = "Malédiction",
		FRAMES_SUFFIX = "F",
		INVULN_LABEL = "Invuln.",
		MASH_LABEL = "Mash",
		MOVE_STRENGTH_ES = "ES",
		MOVE_STRENGTH_HEAVY = "Fort",
		MOVE_STRENGTH_MEDIUM = "Moyen",
		MOVE_STRENGTH_NONE_LIGHT = "Aucun / Faible",
		OPPONENT_OK = "Adversaire OK",
		P1_LAST_HIT_BY_PREFIX = "1P touché en dernier par  : ",
		P1_PUSHBACK_TIMER_PREFIX = "Valeur minut. recul 1P     : ",
		P2_LAST_HIT_BY_PREFIX = "2P touché en dernier par  : ",
		P2_PUSHBACK_TIMER_PREFIX = "Valeur minut. recul 2P     : ",
		PB_LABEL = "PB",
		PB_PUSHBACK_LABEL = "Recul PB",
		PLAYER_OK = "Joueur OK",
		PROJECTILE_ALLOCATION_PREFIX = "Valeur d'allocation de projectile: ",
		PURSUIT_OK = "Poursuite OK",
		THROW_INVULN_LABEL = "Invuln. choppe"
	},
	utilities = {
		DEBUG_JSON_NOT_FOUND = "Failed to find json file \"%s\" : %s",
		DEBUG_SAVE_FAILED = "Error: Failed to save training settings to \"%s\""
	},
	vsavscriptv2 = {
		move_names = {
			ANKIHOU = "Ankihou",
			APPLE_FOR_YOU = "Apple For You",
			AQUA_SPREAD_K = "Aqua Spread(K)",
			AQUA_SPREAD_P = "Aqua Spread(P)",
			B = "+B",
			BANANA = "Banana",
			BAT_SPIN = "Bat Spin",
			BEAST_CANNON = "Beast Cannon",
			BEAST_CANNON_D = "Beast Cannon (D)",
			BEAUTIFUL_MEMORY = "Beautiful Memory",
			BIG_BLOW = "Big Blow",
			BIG_BREATH = "Big Breath",
			BIG_BRUNCH = "Big Brunch",
			BIG_EISBAHN = "Big Eisbahn",
			BIG_FREEZER = "Big Freezer",
			BIG_SLEDGE = "Big Sledge",
			BIG_SWING = "Big Swing",
			BIG_TOWERS = "Big Towers",
			BIG_TYPHOON = "Big Typhoon",
			CAT_SPIKE = "Cat Spike",
			CHAOS_FLARE = "Chaos Flare",
			CHEER_FIRE = "Cheer & Fire",
			CHIREITOU = "Chireitou",
			CHUUKADAN = "Chuukadan",
			CLIMB_RAZOR = "Climb Razor",
			COBRA_BLOW = "Cobra Blow",
			COOL_HUNTING = "Cool Hunting",
			CRYPTIC_NEEDLE = "Cryptic Needle",
			CYRSTAL_LANCER = "Cyrstal Lancer",
			C_R = "C>R",
			DANCING_FLASH = "Dancing Flash",
			DARKNESS_ILLUSION = "Darkness Illusion",
			DEATH_HURRICANE = "Death Hurricane",
			DEATH_PHRASE = "Death Phrase",
			DEATH_VOLTAGE = "Death Voltage",
			DELTA_A = "Delta A",
			DELTA_KICK = "Delta Kick",
			DEMON_CRADLE = "Demon Cradle",
			DEMON_PILLION = "Demon Pillion",
			DIO_SEHGA = "Dio Sehga",
			DIRECT_SCISSORS = "Direct Scissors",
			DRAGON_CANNON = "Dragon Cannon",
			ENMA_SEKI = "Enma Seki",
			EVIL_SCREAM = "Evil Scream",
			FINALE_ROSSO = "Finale Rosso",
			FINISHING_SHOWER = "Finishing Shower",
			GEMS_ANGER = "Gems Anger",
			GERDENHEIM_3 = "Gerdenheim 3",
			GIGA_BURN = "Giga Burn",
			GIGA_FOREHEAD = "Giga Forehead",
			GIGA_STAKE = "Giga Stake",
			GLOOMY_PUPPET_SHOW = "Gloomy Puppet Show",
			GYRO_CRUSH = "Gyro Crush",
			HELL_CAT = "Hell Cat",
			HELL_DUNK = "Hell Dunk",
			HELL_GATE = "Hell Gate",
			HENKYOUKI = "Henkyouki",
			HOP_MISSILE = "Hop & Missile",
			HOUTENGEKI = "Houtengeki",
			IAI_GIRI_H = "Iai Giri (H)",
			IAI_GIRI_L = "Iai Giri (L)",
			IRA_SPINTA_A = "Ira Spinta (A)",
			JEALOUSY_FAKE = "Jealousy & Fake",
			KARAME_DAMA = "Karame Dama",
			KIENZAN = "Kienzan",
			KIRISUTE_GOMEN = "Kirisute Gomen",
			LUMINOUS_ILLIUSON = "Luminous Illiuson",
			MASH_KICKS = "Mash Kicks",
			MEGA_SHOCK = "Mega Shock",
			MEGA_SPIKE = "Mega Spike",
			MERRY_TURN = "Merry Turn",
			MIDNIGHT_BLISS = "Midnight Bliss",
			MIDNIGHT_PLEASURE = "Midnight Pleasure",
			MILLION_FLICKER = "Million Flicker",
			MOMENT_SLICE = "Moment Slice",
			MUMMY_DROP = "Mummy Drop",
			MYSTIC_ARROW = "Mystic Arrow",
			NEGATIVE_STOLEN = "Negative Stolen",
			NERO_FATICA = "Nero Fatica",
			ONI_KUBI_HINERI = "Oni Kubi Hineri",
			O_M = "O.M.",
			PHARAOH_DECORATION = "Pharaoh Decoration",
			PHARAOH_MAGIC = "Pharaoh Magic",
			PHARAOH_SALVATION = "Pharaoh Salvation",
			PLEASE_HELP_ME = "Please Help Me",
			POISON_CLOUD = "Poison Cloud",
			PROVA_DI_SERVO = "Prova di Servo",
			QJ = "QJ",
			ROLLING_BUNKLER = "Rolling Bunkler",
			ROYAL_JUDGEMENT = "Royal Judgement",
			R_M = "R.M.",
			SAN_BASSALE = "San Bassale",
			SEA_RAGE = "Sea Rage",
			SENPUUBU = "Senpuubu",
			SENTIMENTAL_TYPHOON = "Sentimental Typhoon",
			SHADOW_BLADE = "Shadow Blade",
			SHINING_FLASH = "Shining Flash",
			SHYNESS_STRIKE = "Shyness & Strike",
			SKULL_STING = "Skull Sting",
			SMILE_MISSILE_H = "Smile & Missile (H)",
			SMILE_MISSILE_L = "Smile & Missile (L)",
			SONIC_WAVE = "Sonic Wave",
			SOUL_FIST = "Soul Fist",
			SOUL_FLASH = "Soul Flash",
			SPELL_OF_TURNING_EAT = "Spell of Turning(Eat)",
			SPELL_OF_TURNING_SPIT = "Spell of Turning(Spit)",
			SPLECIO = "Splecio",
			SPLENDOR_LOVE = "Splendor Love",
			SXP = "SxP",
			TENRAIHA = "Tenraiha",
			THE_DANCE_OF_COFFINS = "The Dance of Coffins",
			THE_PIT_OF_BLAME = "The Pit of Blame",
			THE_PIT_TO_THE_UNDERWORLD = "The Pit to the Underworld",
			THE_WORD_OF_TRUTH = "The Word of Truth",
			THUNDER_BREAK = "Thunder Break",
			TOGAKUBI_SARASHI = "Togakubi Sarashi",
			TRICK_FISH = "Trick Fish",
			TSUJI_HAYATE = "Tsuji Hayate",
			VALKYRIE_TURN = "Valkyrie Turn",
			VECTOR_DRAIN = "Vector Drain",
			WATER_JAIL = "Water Jail",
			WILD_CIRCULAR = "Wild Circular"
		},
		notation = {
			ANY_ATTACK = "N'importe quelle attaque",
			KICK = "Pied",
			KK = "KK",
			PP = "PP",
			PUNCH = "Poing",
			TAUNT = "Provocation"
		},
		ui = {
			ATE_PROJECTILE_PREFIX = "Projectile mangé: ",
			BUBBLE_PREFIX = "Bulle ",
			CURSED_PREFIX = "MAUDIT ",
			DARKFORCE_TIMER_PREFIX = "Minut. Dark Force: ",
			MASH_PREFIX = "Mash: ",
			METER_PREFIX = "Jauge: ",
			PLACE_PREFIX = "Position: ",
			PROJECTILE = "Projectile",
			RED_LIFE_PREFIX = "Vie rouge: ",
			TAUNTS_PREFIX = "Provocations: ",
			TIMER_PREFIX = "Minuteur: ",
			WHITE_LIFE_PREFIX = "Vie blanche: "
		}
	}
}
