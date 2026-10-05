-- GENERATED FILE -- do not edit by hand.
-- Regenerate with: lua tools/build_locales.lua
-- Source: strings_en.lua (English) + locales/<code>.lua (overrides).

return {
	combo_tracker = {
		DAMAGE_PREFIX = "Damage: ",
		HITS_PREFIX = "Hits: "
	},
	cps2_hitboxes = {
		DEBUG_GOT_BOXES = "Caixas obtidas...",
		DEBUG_HITBOX_RIGHT = "Hitbox direita",
		DEBUG_HURTBOX_LEFT = "hurtbox esquerda",
		DEBUG_P2_HURTBOX = "Hurtbox 2P",
		DEBUG_UNSUPPORTED_GAME = "jogo não suportado: ",
		DISTANCE_PREFIX = "Distância: "
	},
	framedata = {
		DEBUG_DISABLING_FRAMESKIP = "* desativando frameskip",
		DEBUG_DISABLING_PROJ_SLOWDOWN = "* desativando lentidão de projétil",
		HEADER = "início	rec.atq.	hitstun	vant.fr.	hitfreeze",
		NOT_PREPARED_PREFIX = "não preparado para ",
		NOT_PREPARED_SUFFIX = " dados de frames"
	},
	game_scale = {
		FIT_TO_WINDOW = "fit to window",
		FIT_TO_WINDOW_CLAMPED = "fit to window (no whole multiple fits)"
	},
	guard_cancel = {
		DEBUG_ONE_FRAME_SPECIAL_COUNTER = "executando contra especial de 1 frame",
		DEBUG_ONE_FRAME_SPECIAL_REV = "executando reversal especial de 1 frame",
		DEBUG_QUEUE_CA_SUFFIX = " - enfileirar contra",
		NO_FREQUENCY_SET = "Ação de defesa não executada. Nenhuma frequência definida"
	},
	gui_register = {
		CONTROLS_HELP = "Open Input --> Map Game Inputs --> Lua Hotkey 1 e defina para o botão de menu\
Volume Up para gravar dummy    Volume Down para reproduzir \
Lua Hotkey 4 para voltar ao CSS a qualquer momento",
		SELECTED_STAGE_PREFIX = "Estágio selecionado: "
	},
	health_and_meter = {
		RED_DMG_PREFIX = "Dano vermelho: ",
		TOTAL_DMG_PREFIX = "Dano total   : ",
		WHITE_DMG_PREFIX = "Dano branco  : "
	},
	hud = {
		ATK_DASH_GAP_HEADER = "Gap\
entre\
ATK\
Dash",
		CONTROLLING_P1 = "Controlando: 1P",
		CONTROLLING_P2 = "Controlando: 2P",
		DASH_ATK_EVENT_FORMAT = "%dF %dT",
		DASH_ATK_HEADER = "Dash\
ATK",
		DASH_INTERVAL_HEADER = "Tempo\
entre\
Dash",
		DASH_LENGTH_HEADER = "Dur.\
Dash",
		FRAME_GAP_HEADER = "Gap de frames",
		IAD_HEIGHT_AVG_PREFIX = "Altura IAD. Méd:",
		JUMP_IN_FRAMES_PREFIX = "Frames de jump-in: ",
		PAUSED = ": Pausado",
		PB_COUNT_PREFIX = "Contagem PB: ",
		PB_FAIL_PREFIX = "Falha: ",
		PB_PASS_PREFIX = "Sucesso: ",
		PB_TOTAL_PREFIX = "Total: ",
		PLAYING = ": Reproduzindo",
		RECORDING = ": Gravando",
		RECORDING_WHILE_PLAYING = ": Gravando enquanto reproduz",
		SHORT_HOPS_PREFIX = "Short hops: ",
		SHORT_HOPS_ZERO = "Short hops: 0",
		SHORT_HOP_FROWNY = ":(",
		SHORT_HOP_SMILEY = ":)",
		SLOT_PREFIX = "Slot ",
		TRI_DIST_PREFIX = "Dist. Tri: ",
		UBK_BOTH = "Ambos",
		UBK_CROUCHING = "Agachado",
		UBK_NONE = "SEM UBK",
		UBK_STANDING = "Em pé",
		X_DIST_PREFIX = "Dist. X: ",
		Y_DIST_PREFIX = "Dist. Y: "
	},
	input_display = {
		DEBUG_BUTTON_SUFFIX = " botões",
		DEBUG_GENERIC = "Visor de inputs genérico",
		DEBUG_GENERIC_PREFIX = "Visor de inputs genérico: ",
		DEBUG_NO_JOYSTICK = ", sem joystick",
		DEBUG_PLAYER_SUFFIX = " jogadores, ",
		DEBUG_UNABLE_TO_OPEN_PREFIX = "Aviso: não foi possível abrir '",
		DEBUG_UNABLE_TO_OPEN_SUFFIX = "'"
	},
	macro = {
		CANCELED_PLAYBACK_PREFIX = "Reprodução cancelada no frame ",
		CONVERTED_PREFIX = "Convertido ",
		DEFAULT_LONGLINE = "Usando longline padrão: 60",
		DEFAULT_LONGPRESS = "Usando longpress padrão: 10",
		DEFAULT_LONGWAIT = "Usando longwait padrão: 4",
		DESYNC_WARNING = "Com este emulador, carregar um save durante uma macro causará dessincronização.",
		ERROR_UNABLE_TO_OPEN_PREFIX = "Erro: não foi possível abrir '",
		ERR_MACRO_MISMATCH_PREFIX = "Erro: a macro carregada não corresponde à macro atual no frame ",
		ERR_NO_MACRO_DATA = "Erro: o estado carregado não tem dados de macro",
		FOR_PLAYBACK = "para reproduzir.",
		FOR_RECORDING = "para gravar.",
		FRAMES_PAREN_SUFFIX = " frames)",
		FRAMES_TO = "frames para",
		FRAMES_WORD = "frames.",
		GENERIC_BUTTON_SUFFIX = " botões",
		GENERIC_JOYSTICK_MID = " joystick, ",
		GENERIC_MODULE_PREFIX = "módulo genérico: ",
		GENERIC_NO = "sem",
		GENERIC_NO_STICK_OR_BUTTONS = "módulo genérico: não encontrou stick nem botões",
		GENERIC_PLAYER_SUFFIX = " jogadores, ",
		GENERIC_WAY = " vias",
		INCREMENTAL_WAIT_MID = "; espera incremental: ",
		IN_INCREMENTAL_WAIT_MODE = " em modo de espera incremental",
		IN_LOOP_MODE = " em modo loop",
		LOADED_FROM_SLOT = "Carregado do slot",
		LOOP_MODE_PREFIX = "Modo loop: ",
		MACRO_FINISHED = "Reprodução da macro finalizada.",
		MACRO_PLAYING_PREFIX = "reproduzindo macro: ",
		MACRO_RECORDING_PREFIX = "gravando macro: ",
		NOW_PLAYING_PREFIX = "Reproduzindo ",
		NO_HOTKEY_DEFINED = "* Nenhuma hotkey definida ",
		NO_SLOTS_SELECTED = "Nenhum slot selecionado para reprodução aleatória",
		OFF = "desligado",
		ON = "ligado",
		OPEN_PAREN = " (",
		PAUSE_MODE_PREFIX = "Modo de pausa após reprodução: ",
		PERIOD = ".",
		PRESS_MID = "' ",
		PRESS_PREFIX = "* Aperte '",
		QUOTE_SUFFIX = "'",
		RECORDED_PREFIX = "Gravados",
		RESAVE_HINT = "Salve novamente este savestate com o script rodando e inativo para evitar problemas.",
		RESUMED_FROM_FRAME_PREFIX = "Retomado do frame ",
		SAVED_PROGRESS = "Progresso salvo no slot",
		SAVESTATE_NO_FRAMECOUNT_PREFIX = "O savestate ",
		SAVESTATE_NO_FRAMECOUNT_SUFFIX = " não tem dados de framecount. Esta macro pode não reproduzir corretamente!",
		STARTED_RECORDING = "Gravação iniciada.",
		STOPPED_AT_WAIT_PREFIX = "Parado na duração de espera = ",
		STOPPED_LOOPING_PREFIX = "Reprodução em loop parada no frame ",
		STOPPED_NO_INPUT_PREFIX = "Gravação parada: nenhum input foi inserido em",
		STOPPED_ZERO_FRAMES = "Gravação parada após zero frames.",
		SYMBOL_COMMAND_HEADER = "Símbolo:	Comando:",
		TO_MID = " para ",
		TO_TOGGLE_LOOP = "para alternar o modo loop ou ajustar o incremento de espera.",
		TO_TOGGLE_PAUSE = "para alternar a pausa após a reprodução.",
		WAIT_CONSTANT = " (constante)",
		WAIT_DECREASING = " (decrescente)",
		WAIT_INCREASING = " (crescente)",
		WARN_FRAME_MID = ", frame ",
		WARN_LINE_PREFIX = "Aviso (linha ",
		WARN_LINE_SUFFIX = "):",
		WARN_PREFIX = "Aviso:",
		WARN_RESERVED_MAPPED_MID = "' está mapeado para '",
		WARN_RESERVED_MAPPED_PREFIX = "Aviso: o caractere reservado '",
		WARN_RESERVED_MAPPED_SUFFIX = "'.",
		WARN_RESERVED_PART_MID = "' faz parte do símbolo '",
		WARN_RESERVED_PART_SUFFIX = "'.",
		WARN_SYMBOL_MID = "' ('",
		WARN_SYMBOL_PREFIX = "Aviso: o símbolo de '",
		WARN_SYMBOL_SUFFIX = "') deve ser um único caractere.",
		WARN_UNABLE_TO_OPEN_PREFIX = "Aviso: não foi possível abrir '",
		WHILE_PLAYING_FRAME = "enquanto reproduz o frame",
		WHILE_RECORDING_FRAME = "enquanto grava o frame"
	},
	menu = {
		categories = {
			DISPLAY = "Tela",
			ETC = "Outros",
			GAUGE = "Medidores",
			MARGINS = "Margens",
			MATCHUP = "Matchup",
			PLAYER = "Jogador",
			RECORDING = "Gravação",
			TEST_MENU = "Menu de teste",
			VIDEO = "Vídeo"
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
				"Nenhum",
				"Baixo-trás",
				"Baixo",
				"Baixo-frente",
				"Trás",
				"Frente",
				"Cima-trás",
				"Cima",
				"Cima-frente"
			},
			GC_BUTTON = {
				"Nenhum",
				"Soco",
				"Chute",
				"Três socos",
				"Três chutes"
			},
			GUARD = {
				"Nenhum",
				"Defesa em pé",
				"Autodefesa",
				"Defesa total"
			},
			GUARD_ACTION_TYPE = {
				"Nenhum",
				"Guard Cancel",
				"Push Block",
				"Reversal - Por personagem",
				"Reversal - Gravação",
				"Reversal - Especificado",
				"Contra-ataque - Por personagem",
				"Contra-ataque - Especificado",
				"Contra-ataque - Gravação",
				"Gravação de PB"
			},
			INPUT_EVENT_TYPE = {
				"Nenhum",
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
				"Padrão",
				"Esquerda",
				"Direita",
				"Topo",
				"Base",
				"Desligado"
			},
			MARGIN_SHRINK = {
				"Padrão",
				"Pode reduzir o jogo",
				"Nunca reduzir o jogo"
			},
			MARGIN_THICK = {
				"Padrão",
				"60 px",
				"90 px",
				"120 px",
				"160 px",
				"200 px",
				"240 px",
				"300 px",
				"Automático (conforme conteúdo)"
			},
			MIN_PB_INPUTS = {
				"Normal",
				"4",
				"5",
				"6"
			},
			PERCENT_5 = {
				"Nenhum",
				"25%",
				"50%",
				"75%",
				"100%"
			},
			PUSH_BLOCK_TYPE = {
				"Nenhum",
				"Tudo fraco (6 frames)",
				"Tudo médio (6 frames)",
				"Tudo forte (6 frames)",
				"Ascendente (LP,LK,MP,MK,HP,HK)",
				"Descendente (HP,HK,MP,MK,LP,LK)"
			},
			RECORDING_SLOT = {
				"Última gravação",
				"Slot 1",
				"Slot 2",
				"Slot 3",
				"Slot 4",
				"Slot 5"
			},
			REVERSAL_STRENGTH = {
				"Fraco",
				"Médio",
				"Forte",
				"ES"
			},
			ROLL_DIRECTION = {
				"Nenhum",
				"Aproximar",
				"Afastar",
				"Aleatório (tudo)",
				"Aleatório (só esq/dir)"
			},
			SHOW_PUSHBOX_DISTANCE = {
				"Desligado",
				"Só X",
				"X,Y,Triângulo"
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
				"Padrão do jogo",
				"Oculto"
			}
		},
		descriptions = {
			ANAK_PROJECTILE_DESC = "Escolha qual projétil o Anakaris comeu",
			ATTACK_DASH_GAP_TRAINER_DESC = "Mostra os frames entre a recuperação de um ataque.\
e o início de um dash.\
Mostrado sob Dash ATK CNCL na GUI.",
			BGM_ON_DESC = "Volte ao CSS ao alternar ou a música ficará meio baixa (lua hotkey 4)",
			BISHAMON_UBK_TRAINER_DESC = "Sobrepõe no 2P se você está em distância imbloqueável agachado ou em pé\
 para Karame Dama ou Bricks",
			COMBO_COUNTER_DESC = "Shows a running hit count + damage total while a combo is in progress.\
Known limitation: can't yet tell a real hit from a blocked chip-damage string, so a blocked string may count as hits.",
			COUNTER_ATTACK_BUTTON_DESC = "Em geral a força do golpe usado\
Se a direção for nenhuma, pode ser usado como contragolpe",
			COUNTER_ATTACK_STICK_DESC = "O comando a ser inserido no reversal ou contras. Note que são feitos manualmente\
após a janela de reversal, ex.: a direção vem x frames \
após o frame perfeito, onde x é o número de inputs necessários para executar \
o golpe; em geral prefira especiais de 1f por personagem",
			DAMAGE_CALC_DESC = "Mostra um cálculo de dano.\
Os cálculos são refeitos a cada acerto",
			DASH_ATTACK_CANCEL_TRAINER_DESC = "Mostra os frames entre iniciar um dash.\
e o início de um ataque\
Mostrado sob GAP BTW ATK Dash na GUI.",
			DASH_INTERVAL_TRAINER_DESC = "Mostra quantos frames há entre os dashes\
Verde é melhor! Vermelho é pior!",
			DASH_TIME_TRAINER_DESC = "Mostra por quantos frames você deu dash.\
Se for Sasquatch, as carinhas indicam o sucesso do short hop.\
Verde é melhor! Vermelho é pior!",
			DISPLAY_HITBOXES_DESC = "Mostra os hitboxes de 1P e 2P",
			DUMMY_NEUTRAL_DESC = "O dummy manterá esta direção.",
			ENABLE_SLOT_DESC = "Ativa este slot para gravação aleatória",
			FRAME_DATA_DESC = "Mostra um detalhamento dos dados de frames. \
Lembre que está sujeito ao frameskip do turbo 3\
Além disso o FBNEO costuma estar um ou dois frames off :(\
Se tiver interesse, a versão MAME-RR é precisa.",
			FRAME_TRAP_TRAINER_DESC = "Mostra o gap de frames entre.\
acertos ou bloqueios no 2P",
			GAME_SPEED_DESC = "Muda a velocidade do jogo\
0 = normal, 1-3 = turbo 1-3",
			GC_BUTTON_DESC_LIST = {
				"Escolha um botão de GC"
			},
			GC_DELAY_DESC = "Em geral esta opção atrasa a ação de defesa.\
Use para um GC ou PB mais tardio\
ou para criar situações de pulo + botão, ou dash + botão",
			GC_FREQ_DESC = "Use para aleatorizar se a ação de defesa é executada",
			GC_TRAINER_DESC = "Esta opção mostra a janela de GC no visor de inputs.\
O GC verde aparece quando a janela começa,\
e vermelho quando é executado ou termina.",
			GUARD_ACTION_TYPE_DEFAULT_DESC = "Use isto para configurar vários contra-ataques.",
			GUARD_ACTION_TYPE_DESC_LIST = {
				"Nenhuma ação de defesa será executada",
				"O dummy inserirá um guard cancel manualmente.\
Você pode atrasá-lo com a opção de atraso para conseguir GCs mais tardios\
Você também pode definir a frequência para que seja executado aleatoriamente",
				"O dummy inserirá um push block manualmente.\
Você pode escolher o tipo, lembre que os L/M/H garantidos são 12 frames no total.\
Você pode atrasá-lo com a opção de atraso para conseguir PBs mais tardios\
Você também pode definir a frequência para que seja executado aleatoriamente",
				"Especifique um golpe especial por personagem.\
a ser executado após o dummy tomar dano, bloquear ou levantar",
				"Uma gravação será reproduzida após o oponente bloquear, tomar dano ou levantar.\
A gravação reproduzida pode ser definida na aba 'Recording'.\
Pode ser especificada ou aleatória\
Para notas sobre timing leia as notas de 'True Reversal'",
				"Especifique um input a ser executado após o dummy tomar dano, bloquear ou levantar.\
Para notas sobre timing leia as notas de 'True Reversal'",
				"Especifique uma ação a ser executada após o dummy bloquear.\
Para notas sobre timing leia as notas de 'True Reversal'",
				"Uma gravação será reproduzida após o oponente terminar de bloquear.\
A gravação reproduzida pode ser definida na aba 'Recording'.\
Pode ser especificada ou aleatória\
Para notas sobre timing leia as notas de 'True Reversal'",
				"USE POR SUA CONTA E RISCO (COSTUMA TRAVAR)\
Especifique um golpe especial por personagem.\
a ser executado após o dummy terminar de bloquear",
				"Reproduzir gravação após o pushblock"
			},
			GUARD_DESC = "Autodefesa bloqueará tudo, incluindo setups imbloqueáveis.\
Defesa fará o dummy tocar trás por um frame para colocá-lo em proxy block.\
Atualmente não funciona com todos os golpes.",
			HUD_DESC = "Mostra os valores de vida e medidor",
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
			IAD_TRAINER_DESC = "Esta opção mostra a ALTURA dos seus últimos air dashes.\
Verde é melhor! Vermelho é pior!",
			INFINITE_DF_DESC = "O timer de dark force será mantido em um valor.\
Desative para terminar!",
			INFINITE_TIME_DESC = "Freezes the round timer so the match never times out.",
			INSTANT_METER_REFILL_DESC = "Keeps this player's super meter pinned at max every frame.",
			JUMP_IN_TRAINER_DESC = "Mostra a diferença de frames entre o 2P ser atingido e seu personagem aterrissar",
			LANGUAGE_DESC = "Seleciona o idioma da interface.\
Entra em vigor ao recarregar o script Lua.",
			LEI_LEI_STUN_ITEM_DESC = "Lei-Lei sempre lançará um item de stun",
			LILITH_GPS_DESC = "Selecione qual Gloomy Puppet Show a Lilith fará.\
0 = aleatório",
			LOOPED_PLAYBACK_DESC = "O slot de reprodução será reproduzido quando a gravação atual terminar\
Isto funciona com os slots de reprodução aleatória ativados abaixo\
assim como com as ações de defesa",
			MARGIN_INPUTS_P1_DESC = "Em qual margem aparecem os comandos do 1P.\
Padrão põe o 1P à esquerda e o 2P à direita.\
Desligado oculta a coluna e devolve o espaço ao jogo.\
Apontar os dois jogadores para o mesmo lado é recusado, com aviso naquela margem: nunca escolhe um vencedor.",
			MARGIN_INPUTS_P2_DESC = "Em qual margem aparecem os comandos do 2P.\
Padrão põe o 1P à esquerda e o 2P à direita.\
Desligado oculta a coluna e devolve o espaço ao jogo.\
Apontar os dois jogadores para o mesmo lado é recusado, com aviso naquela margem: nunca escolhe um vencedor.",
			MARGIN_LEGEND_DESC = "Em qual margem aparece a legenda de fases: a chave das cores da barra de frames.\
O padrão é a faixa inferior.\
Antes era desenhada sobre a área de jogo, onde tinha de ser pequena; numa faixa não cobre nada.",
			MARGIN_SHRINK_DESC = "Se uma margem pode encolher a imagem do jogo para abrir espaço.\
Padrão (e Pode reduzir o jogo) permite: gastam-se primeiro as barras pretas e, passadas essas, o jogo encolhe.\
Nunca reduzir o jogo mantém a imagem no tamanho, então as margens só usam as barras que o ajuste de proporção já desperdiçava; numa janela parecida com o formato do jogo isso pode significar nenhuma margem, e elas dirão isso.",
			MARGIN_THICK_DESC = "Espessura que esta margem pede.\
Padrão é uma largura FIXA para uma coluna de comandos: o mesmo número independentemente do que você aperta e do modo do visor, então a imagem do jogo nunca muda de tamanho sob você. Para uma faixa, Padrão se ajusta ao que foi publicado nela.\
Automático ajusta a coluna ao conteúdo: mais estreita, mas se move.\
Uma margem gasta primeiro as barras pretas (são de graça) e só depois tira espaço do jogo.\
Um lado estreito demais para dizer algo verdadeiro é removido inteiro em vez de meio desenhado, e uma espessura que não pôde ser respeitada avisa com \"narrowed\".",
			MATCHUP_GO_DESC = "Return to character select and load the matchup above.\
The cursors are driven automatically.",
			MATCHUP_P1_DESC = "Character P1 will play in the next matchup",
			MATCHUP_P2_DESC = "Character P2 will play in the next matchup",
			MAX_LIFE_DESC = "A vida máxima, 288 são duas barras",
			MIN_PB_INPUTS_DESC = "Define o número mínimo de inputs para conseguir um tech hit (pushblock).\
Normal = 3 inputs, como de costume",
			MOVELIST_DESC = "Mostra uma lista de golpes por personagem",
			P2_BLOCK_CHANCE_DESC = "Aleatorizar a defesa",
			P2_REVERSAL_LIST_DESC = "Estes são reversals de 1f ativados por hacks de código. Os inputs não são executados.\
Tenha cuidado! Por exemplo, agarrões não podem ser feitos com fracos\
EX deve ser feito com o valor ES",
			P2_REVERSAL_LIST_INITIAL_DESC_LIST = {
				"Use um reversal hehe"
			},
			P2_REVERSAL_STRENGTH_DESC = "A força do reversal,\
Use os valores normais do jogo (ex.: EX para golpes EX)",
			PB_COUNTER_DESC = "Esta opção registra quantos botões de PB foram detectados durante a janela de pushblock",
			PB_STATS_DESC = "Mostra suas tentativas de pushblock bem-sucedidas, falhas e totais.\
 Desligar e ligar este recurso zera os dados",
			PB_TYPE_DESC_LIST = {
				"Nenhum push block será executado",
				"Um Push block fraco será inserido.\
 Leva 12 frames ex.: (lp, sem input) x 6 ",
				"Um Push block médio será inserido.\
Leva 12 frames ex.: (mp, sem input) x 6 ",
				"Um Push block forte será inserido.\
Leva 12 frames ex.: (hp, sem input) x 6 ",
				"Um push block ascendente será inserido.\
Leva 6 frames",
				"Um push block descendente será inserido.\
Leva 6 frames"
			},
			PUSHBOX_AXIS_DESC = "Mostra o centro X do pushbox",
			PUSHBOX_DISTANCE_DESC = "Dá uma representação numérica / visual das distâncias entre os personagens",
			RANDOM_PLAYBACK_DESC = "Pode ser usado de duas formas:\
 1) Arquivo de reprodução aleatório no reversal\
 2) Em modo de reprodução em loop, um arquivo aleatório será \
    reproduzido quando a gravação atual terminar",
			RECORDING_GUI_DESC = "Mostra o estado atual da gravação",
			RECORDING_SLOT_DESC = "Escolha um slot de reprodução/gravação\
Será sobrescrito pela reprodução aleatória",
			REFILL_TIMER_DESC = "Este timer controla quando a barra de vida será recarregada.\
Ocorre estes segundos após ser atingido",
			ROLL_DIRECTION_DESC = "Determina para qual direção o dummy vai rolar ao cair",
			SHORT_HOP_COUNTER_DESC = "Mostra quantos short hops você.\
fez seguidos com o Sasquatch",
			TECH_THROWS_DESC = "O dummy fará tech de agarrão nesta %.",
			TEST_AUTO_GUARD_SELECT_DESC = "Permite escolher auto-defesa na seleção de personagem.\
Vale na PRÓXIMA seleção de personagem, que é onde o jogo lê isso.",
			TEST_BATS_PER_GAME_DESC = "Bats por partida do menu de teste do gabinete.\
Vale na PRÓXIMA PARTIDA, pelo mesmo motivo da Dificuldade.",
			TEST_DAMAGE_LEVEL_DESC = "Nível de dano do menu de teste do gabinete.\
Vale já no próximo acerto: o jogo lê este byte ao calcular o dano.",
			TEST_DIFFICULTY_DESC = "Dificuldade do menu de teste do gabinete.\
Vale na PRÓXIMA PARTIDA: o jogo a copia para seu byte de trabalho ao iniciar.",
			TEST_Y_FLIP_DESC = "Inverte a tela verticalmente (ajuste do eixo Y do monitor).\
Vale imediatamente.",
			TRUE_REVERSAL_DESC = "Ativar isto significa que um reversal exato será usado\
Em velocidade turbo, um reversal exato de 1 frame só é possível 75% das vezes,\
Pela falta de granularidade da implementação LUA do FBNeo, outras ações de\
reversal ficam 1-2 frames após o momento mais cedo possível de reversal",
			USE_CHARACTER_SPECIFIC_SLOTS_DESC = "Ativar isto usa slots de gravação/reprodução por personagem do 2P\
Caso contrário são usados slots não específicos de personagem",
			USE_RECORDING_SAVESTATE_DESC = "BETA! EXPERIMENTAL! (Mas funciona!)\
Cria um savestate quando você aperta gravar, e o carrega antes de reproduzir.\
Use para treino sensível ao timing. MUITO ÚTIL!!!!",
			VIDEO_HIDE_BACKGROUND_DESC = "Oculta o cenário (as três camadas de scroll).\
Os lutadores e as barras de vida ficam: são sprites.\
É só um ajuste de imagem: não mexe na memória do jogo, então não entra no savestate nem afeta replays.\
\"Padrão do jogo\" devolve exatamente o que estava lá.",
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
			VIDEO_HIDE_SPRITES_DESC = "Oculta todo o plano de sprites: leva os LUTADORES junto com o HUD.\
Não existe opção só para o HUD: medido em 2026-08-06, todos os objetos do VSAV ficam numa única faixa de prioridade do hardware, então nada separa as barras de vida dos personagens.\
Útil para ver um cenário sozinho.\
\"Padrão do jogo\" devolve exatamente o que estava lá.",
			VIDEO_SHOW_EVERYTHING_DESC = "Put every row in this category back to Game Default, in one press.\
The way out of a black screen: the menu is drawn by the script, not by the emulated hardware, so it is still here however much is hidden.\
Restores through the same path Game Default uses -- exactly the bits this menu cleared, and nothing else."
		},
		labels = {
			ANAK_PROJECTILE = "Projétil de Anakaris",
			ATTACK_DASH_GAP_TRAINER = "Mostrar gap ataque-dash",
			BGM_ON = "Música ligada",
			BISHAMON_UBK_TRAINER = "Mostrar treinador UBK de Bishamon",
			COMBO_COUNTER = "Show Combo Counter",
			COUNTER_ATTACK_BUTTON = "Botão de Reversal/Contra",
			COUNTER_ATTACK_STICK = "Comando de Reversal/Contra",
			CURSE_TIMER = "Mostrar timer de maldição",
			DAMAGE_CALC = "Mostrar cálculo de dano",
			DASH_ATTACK_CANCEL_TRAINER = "Mostrar cancel de dash-ataque",
			DASH_INTERVAL_TRAINER = "Mostrar intervalo de dashes",
			DASH_TIME_TRAINER = "Mostrar tempo de dash",
			DISPLAY_HITBOXES = "Mostrar hitboxes",
			DUMMY_NEUTRAL = "Pose",
			ENABLE_SLOT_1 = "Ativar slot 1",
			ENABLE_SLOT_2 = "Ativar slot 2",
			ENABLE_SLOT_3 = "Ativar slot 3",
			ENABLE_SLOT_4 = "Ativar slot 4",
			ENABLE_SLOT_5 = "Ativar slot 5",
			FRAME_DATA = "Dados de frames",
			FRAME_TRAP_TRAINER = "Mostrar treinador de frame trap",
			GAME_SPEED = "Velocidade do jogo",
			GC_BUTTON = "Botão de Guard Cancel",
			GC_DELAY = "Atraso de GC/PB/cancel de dash",
			GC_FREQ = "Frequência de ação de defesa",
			GC_TRAINER = "Mostrar treinador de GC",
			GUARD = "Defesa",
			GUARD_ACTION_TYPE = "Tipo de ação de defesa",
			HUD = "HUD",
			HUD_HIDE_P1_FRAME = "P1 Bar Surround",
			HUD_HIDE_P1_GAUGE = "P1 Life Bar",
			HUD_HIDE_P1_NAME = "P1 Name Plate",
			HUD_HIDE_P1_OUTER = "P1 Outer Pair",
			HUD_HIDE_P2_FRAME = "P2 Bar Surround",
			HUD_HIDE_P2_GAUGE = "P2 Life Bar",
			HUD_HIDE_P2_NAME = "P2 Name Plate",
			HUD_HIDE_P2_OUTER = "P2 Outer Pair",
			IAD_TRAINER = "Mostrar treinador de IAD",
			INFINITE_TIME = "Infinite Round Timer",
			INVULN_TIMER = "Mostrar timer de invulnerabilidade",
			JUMP_IN_TRAINER = "Mostrar treinador de jump-in",
			LANGUAGE = "Idioma",
			LEI_LEI_STUN_ITEM = "Lei-Lei sempre joga item de stun",
			LILITH_GPS = "Gloomy Puppet Show",
			LOOPED_PLAYBACK = "Reprodução em loop",
			MARGIN_INPUTS_P1 = "Visor de comandos 1P",
			MARGIN_INPUTS_P2 = "Visor de comandos 2P",
			MARGIN_LEGEND = "Legenda de fases",
			MARGIN_SHRINK = "O jogo pode encolher",
			MARGIN_THICK_BOTTOM = "Tamanho da margem inferior",
			MARGIN_THICK_LEFT = "Tamanho da margem esquerda",
			MARGIN_THICK_RIGHT = "Tamanho da margem direita",
			MARGIN_THICK_TOP = "Tamanho da margem superior",
			MASH_TIMER = "Mostrar timer de mash",
			MATCHUP_GO = "Load This Matchup",
			MATCHUP_P1 = "P1 Character",
			MATCHUP_P2 = "P2 Character",
			MIN_PB_INPUTS = "Mín. inputs de PB",
			MOVELIST = "Lista de golpes",
			MOVE_STRENGTH_TESTING = "Teste: bug de pushback atrasado de PB ",
			P1_INFINITE_DF = "Dark Force infinito 1P",
			P1_INSTANT_METER_REFILL = "P1 Instant Meter Refill",
			P1_MAX_LIFE = "Vida máx. 1P",
			P1_REFILL_TIMER = "Timer de recarga 1P (seg)",
			P1_REVERSAL_LIST = "Lista de Reversal 1P",
			P2_BLOCK_CHANCE = "% de defesa aleatória 2P",
			P2_INFINITE_DF = "Dark Force infinito 2P",
			P2_INSTANT_METER_REFILL = "P2 Instant Meter Refill",
			P2_MAX_LIFE = "Vida máx. 2P",
			P2_REFILL_TIMER = "Timer de recarga 2P (seg)",
			P2_REVERSAL_LIST = "Lista de Reversal 2P",
			P2_REVERSAL_LIST_INITIAL = "Reversals por personagem 2P",
			P2_REVERSAL_STRENGTH = "Força",
			PB_COUNTER = "Mostrar contador de Push Block",
			PB_PUSHBACK_TIMER = "Mostrar timer de pushback de PB",
			PB_STATS = "Mostrar estatísticas de PB",
			PB_TIMER = "Mostrar timer de Push Block",
			PB_TYPE = "Tipo de Push Block",
			PROJECTILE_COUNT_LIMITER_TESTING = "Teste: limite de projéteis ",
			PURSUIT_INDICATOR = "Mostrar indicador de perseguição",
			PUSHBOX_AXIS = "Mostrar centro X do pushbox",
			PUSHBOX_DISTANCE = "Mostrar distância de pushbox",
			RANDOM_PLAYBACK = "Usar slot de gravação aleatório",
			RECORDING_GUI = "GUI de gravação",
			RECORDING_SLOT = "Slot de gravação",
			REVERSAL_STRENGTH = "Força do Reversal",
			ROLL_DIRECTION = "Levantar",
			SHORT_HOP_COUNTER = "Mostrar contador de short hop",
			TECH_THROWS = "Tech de agarrão",
			TEST_AUTO_GUARD_SELECT = "Seleção livre de auto-defesa",
			TEST_BATS_PER_GAME = "Bats por partida",
			TEST_DAMAGE_LEVEL = "Nível de dano",
			TEST_DIFFICULTY = "Dificuldade",
			TEST_Y_FLIP = "Inverter tela verticalmente",
			THROW_INVULN_TIMER = "Mostrar timer de invuln. a agarrão",
			TRUE_REVERSAL = "Reversal exato",
			USE_CHARACTER_SPECIFIC_SLOTS = "Usar slots por personagem",
			USE_RECORDING_SAVESTATE = "Usar savestate ao gravar",
			VIDEO_HIDE_BACKGROUND = "Ocultar fundo",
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
			VIDEO_HIDE_SPRITES = "Ocultar lutadores + HUD",
			VIDEO_SHOW_EVERYTHING = "Show Everything"
		},
		widget = {
			BUTTON_VALIDATE_LEGEND = "LP: Confirmar",
			NO = "não",
			RESET_DEFAULT_LEGEND = "MP: Restaurar padrão",
			TEXTFIELD_EDIT_LEGEND = "LP/Direita: Próximo   MP/Esquerda: Anterior   LK: Sair da edição",
			TEXTFIELD_IDLE_LEGEND = "LP: Editar   MP: Restaurar padrão",
			YES = "sim"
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
		INPUT_LOG_FORMAT = "ciclo %d; frame %d (tick %d): %d %s",
		STATE_BEGIN = "início",
		STATE_END = "fim",
		TIMESTAMP_FORMAT = "ciclo %d; frame %d (tick %d):"
	},
	tech_hit_inputs = {
		TECH_HIT = "TECH HIT"
	},
	timers = {
		CURSE_LABEL = "Maldição",
		FRAMES_SUFFIX = "F",
		INVULN_LABEL = "Inv.",
		MASH_LABEL = "Mash",
		MOVE_STRENGTH_ES = "ES",
		MOVE_STRENGTH_HEAVY = "Forte",
		MOVE_STRENGTH_MEDIUM = "Médio",
		MOVE_STRENGTH_NONE_LIGHT = "Nenhum / Fraco",
		OPPONENT_OK = "Oponente OK",
		P1_LAST_HIT_BY_PREFIX = "1P atingido por último  : ",
		P1_PUSHBACK_TIMER_PREFIX = "Valor timer pushback 1P : ",
		P2_LAST_HIT_BY_PREFIX = "2P atingido por último  : ",
		P2_PUSHBACK_TIMER_PREFIX = "Valor timer pushback 2P : ",
		PB_LABEL = "PB",
		PB_PUSHBACK_LABEL = "Pushback PB",
		PLAYER_OK = "Jogador OK",
		PROJECTILE_ALLOCATION_PREFIX = "Valor de alocação de projétil: ",
		PURSUIT_OK = "Persec. OK",
		THROW_INVULN_LABEL = "Inv. agarrão"
	},
	utilities = {
		DEBUG_JSON_NOT_FOUND = "Não foi possível encontrar o arquivo json \"%s\" : %s",
		DEBUG_SAVE_FAILED = "Erro: Não foi possível salvar as configurações de treino em \"%s\""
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
			ANY_ATTACK = "Qualquer ataque",
			KICK = "Chute",
			KK = "KK",
			PP = "PP",
			PUNCH = "Soco",
			TAUNT = "Provocação"
		},
		ui = {
			ATE_PROJECTILE_PREFIX = "Projétil comido: ",
			BUBBLE_PREFIX = "Bolha ",
			CURSED_PREFIX = "AMALDIÇOADO ",
			DARKFORCE_TIMER_PREFIX = "Timer Dark Force: ",
			MASH_PREFIX = "Mash: ",
			METER_PREFIX = "Medidor: ",
			PLACE_PREFIX = "Posição: ",
			PROJECTILE = "Projétil",
			RED_LIFE_PREFIX = "Vida vermelha: ",
			TAUNTS_PREFIX = "Provocações: ",
			TIMER_PREFIX = "Timer: ",
			WHITE_LIFE_PREFIX = "Vida branca: "
		}
	}
}
