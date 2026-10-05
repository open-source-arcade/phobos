-- GENERATED FILE -- do not edit by hand.
-- Regenerate with: lua tools/build_locales.lua
-- Source: strings_en.lua (English) + locales/<code>.lua (overrides).

return {
	combo_tracker = {
		DAMAGE_PREFIX = "Damage: ",
		HITS_PREFIX = "Hits: "
	},
	cps2_hitboxes = {
		DEBUG_GOT_BOXES = "Cajas obtenidas...",
		DEBUG_HITBOX_RIGHT = "Hitbox derecha",
		DEBUG_HURTBOX_LEFT = "hurtbox izquierda",
		DEBUG_P2_HURTBOX = "Hurtbox 2P",
		DEBUG_UNSUPPORTED_GAME = "juego no soportado: ",
		DISTANCE_PREFIX = "Distancia: "
	},
	framedata = {
		DEBUG_DISABLING_FRAMESKIP = "* desactivando frameskip",
		DEBUG_DISABLING_PROJ_SLOWDOWN = "* desactivando ralentización de proyectil",
		HEADER = "inicio	rec.atq.	hitstun	vent.fr.	hitfreeze",
		NOT_PREPARED_PREFIX = "no preparado para ",
		NOT_PREPARED_SUFFIX = " datos de frames"
	},
	game_scale = {
		FIT_TO_WINDOW = "fit to window",
		FIT_TO_WINDOW_CLAMPED = "fit to window (no whole multiple fits)"
	},
	guard_cancel = {
		DEBUG_ONE_FRAME_SPECIAL_COUNTER = "ejecutando contra especial de 1 frame",
		DEBUG_ONE_FRAME_SPECIAL_REV = "ejecutando reversal especial de 1 frame",
		DEBUG_QUEUE_CA_SUFFIX = " - encolar contra",
		NO_FREQUENCY_SET = "No se ejecuta acción de guardia. No hay frecuencia fijada"
	},
	gui_register = {
		CONTROLS_HELP = "Open Input --> Map Game Inputs --> Hotkey Lua 1 y asígnala al botón de menú\
Volume Up para grabar maniquí    Volume Down para reproducir \
Hotkey Lua 4 para volver al CSS en cualquier momento",
		SELECTED_STAGE_PREFIX = "Escenario elegido: "
	},
	health_and_meter = {
		RED_DMG_PREFIX = "Daño rojo  : ",
		TOTAL_DMG_PREFIX = "Daño total: ",
		WHITE_DMG_PREFIX = "Daño blanco: "
	},
	hud = {
		ATK_DASH_GAP_HEADER = "Hueco\
ATK\
al\
Dash",
		CONTROLLING_P1 = "Controlando: 1P",
		CONTROLLING_P2 = "Controlando: 2P",
		DASH_ATK_EVENT_FORMAT = "%dF %dT",
		DASH_ATK_HEADER = "Dash\
ATK",
		DASH_INTERVAL_HEADER = "Int.\
entre\
Dash",
		DASH_LENGTH_HEADER = "Dur.\
Dash",
		FRAME_GAP_HEADER = "Hueco de frames",
		IAD_HEIGHT_AVG_PREFIX = "Altura IAD. Prom:",
		JUMP_IN_FRAMES_PREFIX = "Frames de salto: ",
		PAUSED = ": En pausa",
		PB_COUNT_PREFIX = "Cuenta PB: ",
		PB_FAIL_PREFIX = "Fallo: ",
		PB_PASS_PREFIX = "Éxito: ",
		PB_TOTAL_PREFIX = "Total: ",
		PLAYING = ": Reproduciendo",
		RECORDING = ": Grabando",
		RECORDING_WHILE_PLAYING = ": Grabando mientras reproduce",
		SHORT_HOPS_PREFIX = "Short hops: ",
		SHORT_HOPS_ZERO = "Short hops: 0",
		SHORT_HOP_FROWNY = ":(",
		SHORT_HOP_SMILEY = ":)",
		SLOT_PREFIX = "Ranura ",
		TRI_DIST_PREFIX = "Dist. Tri: ",
		UBK_BOTH = "Ambos",
		UBK_CROUCHING = "Agachado",
		UBK_NONE = "SIN UBK",
		UBK_STANDING = "De pie",
		X_DIST_PREFIX = "Dist. X: ",
		Y_DIST_PREFIX = "Dist. Y: "
	},
	input_display = {
		DEBUG_BUTTON_SUFFIX = " botones",
		DEBUG_GENERIC = "Visor de entradas genérico",
		DEBUG_GENERIC_PREFIX = "Visor de entradas genérico: ",
		DEBUG_NO_JOYSTICK = ", sin joystick",
		DEBUG_PLAYER_SUFFIX = " jugadores, ",
		DEBUG_UNABLE_TO_OPEN_PREFIX = "Advertencia: no se pudo abrir '",
		DEBUG_UNABLE_TO_OPEN_SUFFIX = "'"
	},
	macro = {
		CANCELED_PLAYBACK_PREFIX = "Reproducción cancelada en el frame ",
		CONVERTED_PREFIX = "Convertido ",
		DEFAULT_LONGLINE = "Usando longline por defecto: 60",
		DEFAULT_LONGPRESS = "Usando longpress por defecto: 10",
		DEFAULT_LONGWAIT = "Usando longwait por defecto: 4",
		DESYNC_WARNING = "Con este emulador, cargar un savestate durante una macro causará desincronización.",
		ERROR_UNABLE_TO_OPEN_PREFIX = "Error: no se pudo abrir '",
		ERR_MACRO_MISMATCH_PREFIX = "Error: la macro cargada no coincide con la actual en el frame ",
		ERR_NO_MACRO_DATA = "Error: el estado cargado no tiene datos de macro",
		FOR_PLAYBACK = "para reproducir.",
		FOR_RECORDING = "para grabar.",
		FRAMES_PAREN_SUFFIX = " frames)",
		FRAMES_TO = "frames a ",
		FRAMES_WORD = "frames.",
		GENERIC_BUTTON_SUFFIX = " botones",
		GENERIC_JOYSTICK_MID = " joystick, ",
		GENERIC_MODULE_PREFIX = "módulo genérico: ",
		GENERIC_NO = "sin",
		GENERIC_NO_STICK_OR_BUTTONS = "módulo genérico: no se encontró stick ni botones",
		GENERIC_PLAYER_SUFFIX = " jugadores, ",
		GENERIC_WAY = " vías",
		INCREMENTAL_WAIT_MID = "; espera incremental: ",
		IN_INCREMENTAL_WAIT_MODE = " en modo de espera incremental",
		IN_LOOP_MODE = " en modo bucle",
		LOADED_FROM_SLOT = "Cargado desde la ranura",
		LOOP_MODE_PREFIX = "Modo bucle: ",
		MACRO_FINISHED = "Reproducción de macro finalizada.",
		MACRO_PLAYING_PREFIX = "reproduciendo macro: ",
		MACRO_RECORDING_PREFIX = "grabando macro: ",
		NOW_PLAYING_PREFIX = "Reproduciendo ",
		NO_HOTKEY_DEFINED = "* Sin hotkey definida ",
		NO_SLOTS_SELECTED = "No hay ranuras seleccionadas para reproducción aleatoria",
		OFF = "desactivado",
		ON = "activado",
		OPEN_PAREN = " (",
		PAUSE_MODE_PREFIX = "Modo de pausa tras reproducción: ",
		PERIOD = ".",
		PRESS_MID = "' ",
		PRESS_PREFIX = "* Pulsa '",
		QUOTE_SUFFIX = "'",
		RECORDED_PREFIX = "Grabados ",
		RESAVE_HINT = "Vuelve a guardar este savestate con el script en marcha e inactivo para evitar problemas.",
		RESUMED_FROM_FRAME_PREFIX = "Reanudado desde el frame ",
		SAVED_PROGRESS = "Progreso guardado en la ranura",
		SAVESTATE_NO_FRAMECOUNT_PREFIX = "El savestate ",
		SAVESTATE_NO_FRAMECOUNT_SUFFIX = " no tiene datos de framecount. ¡Esta macro podría no reproducirse correctamente!",
		STARTED_RECORDING = "Grabación iniciada.",
		STOPPED_AT_WAIT_PREFIX = "Detenido en duración de espera = ",
		STOPPED_LOOPING_PREFIX = "Reproducción en bucle detenida en el frame ",
		STOPPED_NO_INPUT_PREFIX = "Grabación detenida: no se introdujo ninguna entrada en ",
		STOPPED_ZERO_FRAMES = "Grabación detenida tras cero frames.",
		SYMBOL_COMMAND_HEADER = "Símbolo:	Comando:",
		TO_MID = " a ",
		TO_TOGGLE_LOOP = "para alternar el modo bucle o ajustar el incremento de espera.",
		TO_TOGGLE_PAUSE = "para alternar la pausa tras la reproducción.",
		WAIT_CONSTANT = " (constante)",
		WAIT_DECREASING = " (decreciente)",
		WAIT_INCREASING = " (creciente)",
		WARN_FRAME_MID = ", frame ",
		WARN_LINE_PREFIX = "Advertencia (línea ",
		WARN_LINE_SUFFIX = "):",
		WARN_PREFIX = "Advertencia:",
		WARN_RESERVED_MAPPED_MID = "' está asignado a '",
		WARN_RESERVED_MAPPED_PREFIX = "Advertencia: el carácter reservado '",
		WARN_RESERVED_MAPPED_SUFFIX = "'.",
		WARN_RESERVED_PART_MID = "' forma parte del símbolo '",
		WARN_RESERVED_PART_SUFFIX = "'.",
		WARN_SYMBOL_MID = "' ('",
		WARN_SYMBOL_PREFIX = "Advertencia: el símbolo de '",
		WARN_SYMBOL_SUFFIX = "') debe ser un solo carácter.",
		WARN_UNABLE_TO_OPEN_PREFIX = "Advertencia: no se pudo abrir '",
		WHILE_PLAYING_FRAME = "mientras reproduce el frame",
		WHILE_RECORDING_FRAME = "mientras graba el frame"
	},
	menu = {
		categories = {
			DISPLAY = "Pantalla",
			ETC = "Otros",
			GAUGE = "Medidores",
			MARGINS = "Márgenes",
			MATCHUP = "Matchup",
			PLAYER = "Jugador",
			RECORDING = "Grabación",
			TEST_MENU = "Menú de prueba",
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
				"Ninguno",
				"Abajo-atrás",
				"Abajo",
				"Abajo-adelante",
				"Atrás",
				"Adelante",
				"Arriba-atrás",
				"Arriba",
				"Arriba-adelante"
			},
			GC_BUTTON = {
				"Ninguno",
				"Puño",
				"Patada",
				"Tres puños",
				"Tres patadas"
			},
			GUARD = {
				"Ninguno",
				"Guardia de pie",
				"Autoguardia",
				"Guardia total"
			},
			GUARD_ACTION_TYPE = {
				"Ninguno",
				"Guard Cancel",
				"Push Block",
				"Reversal - Por personaje",
				"Reversal - Grabación",
				"Reversal - Especificado",
				"Contra - Por personaje",
				"Contra - Especificado",
				"Contra - Grabación",
				"Grabación de PB"
			},
			INPUT_EVENT_TYPE = {
				"Ninguno",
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
				"Predeterminado",
				"Izquierda",
				"Derecha",
				"Arriba",
				"Abajo",
				"Desactivado"
			},
			MARGIN_SHRINK = {
				"Predeterminado",
				"Puede reducir el juego",
				"Nunca reducir el juego"
			},
			MARGIN_THICK = {
				"Predeterminado",
				"60 px",
				"90 px",
				"120 px",
				"160 px",
				"200 px",
				"240 px",
				"300 px",
				"Automático (según contenido)"
			},
			MIN_PB_INPUTS = {
				"Normal",
				"4",
				"5",
				"6"
			},
			PERCENT_5 = {
				"Ninguno",
				"25%",
				"50%",
				"75%",
				"100%"
			},
			PUSH_BLOCK_TYPE = {
				"Ninguno",
				"Todo débil (6 frames)",
				"Todo medio (6 frames)",
				"Todo fuerte (6 frames)",
				"Ascendente (LP,LK,MP,MK,HP,HK)",
				"Descendente (HP,HK,MP,MK,LP,LK)"
			},
			RECORDING_SLOT = {
				"Última grabación",
				"Ranura 1",
				"Ranura 2",
				"Ranura 3",
				"Ranura 4",
				"Ranura 5"
			},
			REVERSAL_STRENGTH = {
				"Débil",
				"Medio",
				"Fuerte",
				"ES"
			},
			ROLL_DIRECTION = {
				"Ninguno",
				"Hacia",
				"Lejos",
				"Aleatorio (todo)",
				"Aleatorio (solo izq/der)"
			},
			SHOW_PUSHBOX_DISTANCE = {
				"Apagado",
				"Solo X",
				"X,Y,Triángulo"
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
				"Predeterminado",
				"Oculto"
			}
		},
		descriptions = {
			ANAK_PROJECTILE_DESC = "Elige qué proyectil ha comido Anakaris",
			ATTACK_DASH_GAP_TRAINER_DESC = "Muestra los frames entre la recuperación de un ataque.\
y el inicio de un dash.\
Se muestra bajo Dash ATK CNCL en la GUI.",
			BGM_ON_DESC = "Vuelve al CSS al alternar o la música quedará algo baja (hotkey lua 4)",
			BISHAMON_UBK_TRAINER_DESC = "Superpone en 2P si estás a distancia imbloqueable agachado o de pie\
 para Karame Dama o Bricks",
			COMBO_COUNTER_DESC = "Shows a running hit count + damage total while a combo is in progress.\
Known limitation: can't yet tell a real hit from a blocked chip-damage string, so a blocked string may count as hits.",
			COUNTER_ATTACK_BUTTON_DESC = "En general la fuerza del movimiento usado\
Si la dirección es ninguna, sirve como contragolpe",
			COUNTER_ATTACK_STICK_DESC = "El movimiento a ingresar en reversal o contras. Ten en cuenta que se\
realizan manualmente tras la ventana de reversal, es decir la dirección\
va x frames después del frame perfecto, donde x es el número de entradas\
necesarias; en general prefiere los especiales de 1f por personaje",
			DAMAGE_CALC_DESC = "Muestra un cálculo de daño.\
Los cálculos se recalculan al golpear",
			DASH_ATTACK_CANCEL_TRAINER_DESC = "Muestra los frames entre iniciar un dash.\
y el inicio de un ataque\
Se muestra bajo GAP BTW ATK Dash en la GUI.",
			DASH_INTERVAL_TRAINER_DESC = "Muestra cuántos frames hay entre dashes\
¡Verde es mejor! ¡Rojo es peor!",
			DASH_TIME_TRAINER_DESC = "Muestra cuántos frames hiciste dash.\
Si es Sasquatch, las caritas indican el éxito del short hop.\
¡Verde es mejor! ¡Rojo es peor!",
			DISPLAY_HITBOXES_DESC = "Muestra los hitboxes de 1P y 2P",
			DUMMY_NEUTRAL_DESC = "El maniquí mantendrá esta dirección.",
			ENABLE_SLOT_DESC = "Activa esta ranura para grabación aleatoria",
			FRAME_DATA_DESC = "Muestra un desglose de datos de frames. \
Ten en cuenta que está sujeto al frameskip de turbo 3\
Además FBNEO suele estar uno o dos frames desviado :(\
Si te interesa, la versión MAME-RR es precisa.",
			FRAME_TRAP_TRAINER_DESC = "Muestra el hueco de frames entre.\
golpes o bloqueos en 2P",
			GAME_SPEED_DESC = "Cambia la velocidad del juego\
0 = normal, 1-3 = turbo 1-3",
			GC_BUTTON_DESC_LIST = {
				"Elige un botón de GC"
			},
			GC_DELAY_DESC = "En general esta opción retrasa la acción de guardia.\
Úsala para un GC o PB más tardío\
o para crear situaciones de salto+botón o dash+botón",
			GC_FREQ_DESC = "Úsala para aleatorizar si se realiza la acción de guardia",
			GC_TRAINER_DESC = "Esta opción muestra la ventana de GC en el visor de entradas.\
El GC verde aparece cuando empieza la ventana,\
y rojo cuando se realiza o termina.",
			GUARD_ACTION_TYPE_DEFAULT_DESC = "Usa esto para configurar varios contraataques.",
			GUARD_ACTION_TYPE_DESC_LIST = {
				"No se realizará ninguna acción de guardia",
				"El maniquí ingresará un guard cancel manualmente.\
Puedes retrasarlo con la opción de retardo para lograr GCs más tardíos\
También puedes fijar la frecuencia para que se realice al azar",
				"El maniquí ingresará un push block manualmente.\
Puedes elegir el tipo, recuerda que los L/M/H garantizados son 12 frames en total.\
Puedes retrasarlo con la opción de retardo para lograr PBs más tardíos\
También puedes fijar la frecuencia para que se realice al azar",
				"Especifica un movimiento especial por personaje.\
a realizar tras ser golpeado, bloquear o levantarse el maniquí",
				"Se reproducirá una grabación tras que el rival guarde, sea golpeado o se levante.\
La grabación se puede fijar en la pestaña 'Recording'.\
Puede ser especificada o aleatoria\
Para notas de tiempo lee las notas de 'True Reversal'",
				"Especifica una entrada a realizar tras ser golpeado, bloquear o levantarse el maniquí.\
Para notas de tiempo lee las notas de 'True Reversal'",
				"Especifica una acción a realizar tras que el maniquí bloquee.\
Para notas de tiempo lee las notas de 'True Reversal'",
				"Se reproducirá una grabación tras que el rival termine de guardar.\
La grabación se puede fijar en la pestaña 'Recording'.\
Puede ser especificada o aleatoria\
Para notas de tiempo lee las notas de 'True Reversal'",
				"ÚSALO BAJO TU PROPIO RIESGO (SUELE FALLAR)\
Especifica un movimiento especial por personaje.\
a realizar tras que el maniquí termine de bloquear",
				"Reproducir grabación tras el pushblock"
			},
			GUARD_DESC = "La autoguardia bloqueará todo, incluidos los setups imbloqueables.\
Guardia hará que el maniquí toque atrás un frame para ponerlo en proxy block.\
Actualmente no funciona con todos los movimientos.",
			HUD_DESC = "Muestra los valores de vida y medidor",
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
			IAD_TRAINER_DESC = "Esta opción muestra la ALTURA de tus últimos air dashes.\
¡Verde es mejor! ¡Rojo es peor!",
			INFINITE_DF_DESC = "El temporizador de dark force se mantendrá en un valor.\
¡Desactívalo para terminar!",
			INFINITE_TIME_DESC = "Freezes the round timer so the match never times out.",
			INSTANT_METER_REFILL_DESC = "Keeps this player's super meter pinned at max every frame.",
			JUMP_IN_TRAINER_DESC = "Muestra la diferencia de frames entre que 2P es golpeado y tu personaje aterriza",
			LANGUAGE_DESC = "Selecciona el idioma de la interfaz.\
Surte efecto al recargar el script Lua.",
			LEI_LEI_STUN_ITEM_DESC = "Lei-Lei siempre lanzará un objeto de aturdimiento",
			LILITH_GPS_DESC = "Elige qué Gloomy Puppet Show realizará Lilith.\
0 = aleatorio",
			LOOPED_PLAYBACK_DESC = "La ranura de reproducción se reproducirá cuando termine la grabación actual\
Esto funciona con las ranuras de reproducción aleatoria activadas abajo\
así como con las acciones de guardia",
			MARGIN_INPUTS_P1_DESC = "En qué margen se muestran las entradas de 1P.\
Predeterminado pone a 1P a la izquierda y a 2P a la derecha.\
Desactivado oculta la columna y devuelve el espacio al juego.\
Poner a los dos jugadores en el mismo lado se rechaza, y se avisa en ese margen: nunca elige a uno.",
			MARGIN_INPUTS_P2_DESC = "En qué margen se muestran las entradas de 2P.\
Predeterminado pone a 1P a la izquierda y a 2P a la derecha.\
Desactivado oculta la columna y devuelve el espacio al juego.\
Poner a los dos jugadores en el mismo lado se rechaza, y se avisa en ese margen: nunca elige a uno.",
			MARGIN_LEGEND_DESC = "En qué margen se muestra la leyenda de fases: la clave de los colores de la barra de frames.\
Por defecto, la banda inferior.\
Antes se dibujaba sobre el área de juego, donde tenía que ser pequeña; en una banda no tapa nada.",
			MARGIN_SHRINK_DESC = "Si un margen puede encoger la imagen del juego para hacer sitio.\
Predeterminado (y Puede reducir el juego) lo permite: primero se gastan las franjas negras y, pasadas esas, el juego se encoge.\
Nunca reducir el juego mantiene la imagen a su tamaño, así que los márgenes solo usan las franjas que la relación de aspecto ya desperdiciaba; en una ventana parecida a la forma del juego eso puede significar ningún margen, y lo dirán.",
			MARGIN_THICK_DESC = "Grosor que pide este margen.\
Predeterminado es un ancho FIJO para una columna de entradas: el mismo número pulses lo que pulses y sea cual sea el modo del visor, así la imagen del juego nunca cambia de tamaño bajo tus pies. Para una banda, Predeterminado se ajusta a lo que se haya publicado.\
Automático ajusta la columna a su contenido: más estrecha, pero se mueve.\
Un margen gasta primero las franjas negras (son gratis) y solo después quita espacio al juego.\
Un lado demasiado estrecho para decir algo cierto se elimina entero en vez de dibujarse a medias, y un grosor que no se pudo respetar avisa con \"narrowed\".",
			MATCHUP_GO_DESC = "Return to character select and load the matchup above.\
The cursors are driven automatically.",
			MATCHUP_P1_DESC = "Character P1 will play in the next matchup",
			MATCHUP_P2_DESC = "Character P2 will play in the next matchup",
			MAX_LIFE_DESC = "La vida máxima, 288 son dos barras",
			MIN_PB_INPUTS_DESC = "Fija el número mínimo de entradas para lograr un tech hit (pushblock).\
Normal = 3 entradas, como es habitual",
			MOVELIST_DESC = "Muestra una lista de movimientos por personaje",
			P2_BLOCK_CHANCE_DESC = "Aleatorizar la guardia",
			P2_REVERSAL_LIST_DESC = "Estos son reversals de 1f activados por hacks de código. Las entradas no se realizan.\
¡Ten cuidado! Por ejemplo, los agarres no se pueden hacer con débiles\
EX debe hacerse con el valor ES",
			P2_REVERSAL_LIST_INITIAL_DESC_LIST = {
				"Usa un reversal jeje"
			},
			P2_REVERSAL_STRENGTH_DESC = "La fuerza del reversal,\
Usa los valores normales del juego (p.ej. EX para movimientos EX)",
			PB_COUNTER_DESC = "Esta opción registra cuántos botones de PB se detectaron durante la ventana de pushblock",
			PB_STATS_DESC = "Muestra tus intentos de pushblock exitosos, fallidos y totales.\
 Desactivar y activar esta función pone los datos a 0",
			PB_TYPE_DESC_LIST = {
				"No se realizará ningún push block",
				"Se ingresará un Push block débil.\
 Tarda 12 frames p.ej.: (lp, sin entrada) x 6 ",
				"Se ingresará un Push block medio.\
Tarda 12 frames p.ej.: (mp, sin entrada) x 6 ",
				"Se ingresará un Push block fuerte.\
Tarda 12 frames p.ej.: (hp, sin entrada) x 6 ",
				"Se ingresará un push block ascendente.\
Tarda 6 frames",
				"Se ingresará un push block descendente.\
Tarda 6 frames"
			},
			PUSHBOX_AXIS_DESC = "Muestra el centro X del pushbox",
			PUSHBOX_DISTANCE_DESC = "Da una representación numérica / visual de las distancias entre personajes",
			RANDOM_PLAYBACK_DESC = "Se puede usar de dos formas:\
 1) Archivo de reproducción aleatorio en reversal\
 2) En modo bucle, un archivo aleatorio se \
    reproducirá cuando termine la grabación actual",
			RECORDING_GUI_DESC = "Muestra el estado de grabación actual",
			RECORDING_SLOT_DESC = "Elige una ranura de reproducción/grabación\
Será sobrescrita por la reproducción aleatoria",
			REFILL_TIMER_DESC = "Este temporizador controla cuándo se recargará la barra de vida.\
Ocurre estos segundos después de ser golpeado",
			ROLL_DIRECTION_DESC = "Determina hacia qué dirección rodará el maniquí al caer",
			SHORT_HOP_COUNTER_DESC = "Muestra cuántos short hops has.\
hecho seguidos con Sasquatch",
			TECH_THROWS_DESC = "El maniquí hará tech de agarres a este %.",
			TEST_AUTO_GUARD_SELECT_DESC = "Permite elegir auto-guardia en la selección de personaje.\
Se aplica en la PRÓXIMA selección de personaje, que es donde el juego lo lee.",
			TEST_BATS_PER_GAME_DESC = "Bats por partida del menú de prueba del mueble.\
Se aplica en el PRÓXIMO COMBATE, por la misma razón que la Dificultad.",
			TEST_DAMAGE_LEVEL_DESC = "Nivel de daño del menú de prueba del mueble.\
Se aplica en el próximo golpe: el juego lee este byte al calcular el daño.",
			TEST_DIFFICULTY_DESC = "Dificultad del menú de prueba del mueble.\
Se aplica en el PRÓXIMO COMBATE: el juego la copia a su byte de trabajo al empezar.",
			TEST_Y_FLIP_DESC = "Voltea la pantalla verticalmente (ajuste del eje Y del monitor).\
Se aplica de inmediato.",
			TRUE_REVERSAL_DESC = "Activar esto usa un reversal exacto\
A velocidad turbo un reversal exacto de 1 frame solo es posible el 75% de las veces,\
Por la falta de granularidad de la implementación LUA de FBNeo, otras\
acciones de reversal van 1-2 frames tras el reversal más temprano posible",
			USE_CHARACTER_SPECIFIC_SLOTS_DESC = "Activar esto usa ranuras de grabación/reproducción por personaje de 2P\
De lo contrario se usan ranuras no específicas de personaje",
			USE_RECORDING_SAVESTATE_DESC = "¡BETA! ¡EXPERIMENTAL! (¡Pero funciona!)\
Crea un savestate al pulsar grabar, y lo carga antes de reproducir.\
Úsalo para entrenamiento sensible al tiempo. ¡MUY ÚTIL!!!!",
			VIDEO_HIDE_BACKGROUND_DESC = "Oculta el escenario (las tres capas de scroll).\
Los luchadores y las barras de vida se quedan: son sprites.\
Es solo un ajuste de imagen: no toca la memoria del juego, así que no se guarda en un savestate ni afecta a las repeticiones.\
\"Predeterminado\" devuelve exactamente lo que había.",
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
			VIDEO_HIDE_SPRITES_DESC = "Oculta todo el plano de sprites: se lleva a los LUCHADORES además del HUD.\
No hay opción para ocultar solo el HUD: medido el 2026-08-06, todos los objetos de VSAV están en una única banda de prioridad del hardware, así que nada puede separar las barras de vida de los personajes.\
Útil para ver un escenario a solas.\
\"Predeterminado\" devuelve exactamente lo que había.",
			VIDEO_SHOW_EVERYTHING_DESC = "Put every row in this category back to Game Default, in one press.\
The way out of a black screen: the menu is drawn by the script, not by the emulated hardware, so it is still here however much is hidden.\
Restores through the same path Game Default uses -- exactly the bits this menu cleared, and nothing else."
		},
		labels = {
			ANAK_PROJECTILE = "Proyectil de Anakaris",
			ATTACK_DASH_GAP_TRAINER = "Mostrar hueco ataque-dash",
			BGM_ON = "Música activada",
			BISHAMON_UBK_TRAINER = "Mostrar entrenador UBK de Bishamon",
			COMBO_COUNTER = "Show Combo Counter",
			COUNTER_ATTACK_BUTTON = "Botón de Reversal/Contra",
			COUNTER_ATTACK_STICK = "Dirección de Reversal/Contra",
			CURSE_TIMER = "Mostrar temp. de maldición",
			DAMAGE_CALC = "Mostrar cálculo de daño",
			DASH_ATTACK_CANCEL_TRAINER = "Mostrar cancel dash-ataque",
			DASH_INTERVAL_TRAINER = "Mostrar intervalo de dashes",
			DASH_TIME_TRAINER = "Mostrar tiempo de dash",
			DISPLAY_HITBOXES = "Mostrar hitboxes",
			DUMMY_NEUTRAL = "Pose",
			ENABLE_SLOT_1 = "Activar ranura 1",
			ENABLE_SLOT_2 = "Activar ranura 2",
			ENABLE_SLOT_3 = "Activar ranura 3",
			ENABLE_SLOT_4 = "Activar ranura 4",
			ENABLE_SLOT_5 = "Activar ranura 5",
			FRAME_DATA = "Datos de frames",
			FRAME_TRAP_TRAINER = "Mostrar entrenador de frame trap",
			GAME_SPEED = "Velocidad del juego",
			GC_BUTTON = "Botón de Guard Cancel",
			GC_DELAY = "Retardo de GC/PB/cancelación de dash",
			GC_FREQ = "Frecuencia de acción de guardia",
			GC_TRAINER = "Mostrar entrenador de GC",
			GUARD = "Guardia",
			GUARD_ACTION_TYPE = "Tipo de acción de guardia",
			HUD = "HUD",
			HUD_HIDE_P1_FRAME = "P1 Bar Surround",
			HUD_HIDE_P1_GAUGE = "P1 Life Bar",
			HUD_HIDE_P1_NAME = "P1 Name Plate",
			HUD_HIDE_P1_OUTER = "P1 Outer Pair",
			HUD_HIDE_P2_FRAME = "P2 Bar Surround",
			HUD_HIDE_P2_GAUGE = "P2 Life Bar",
			HUD_HIDE_P2_NAME = "P2 Name Plate",
			HUD_HIDE_P2_OUTER = "P2 Outer Pair",
			IAD_TRAINER = "Mostrar entrenador de IAD",
			INFINITE_TIME = "Infinite Round Timer",
			INVULN_TIMER = "Mostrar temp. de invulnerabilidad",
			JUMP_IN_TRAINER = "Mostrar entrenador de salto",
			LANGUAGE = "Idioma",
			LEI_LEI_STUN_ITEM = "Lei-Lei siempre lanza objeto",
			LILITH_GPS = "Gloomy Puppet Show",
			LOOPED_PLAYBACK = "Reproducción en bucle",
			MARGIN_INPUTS_P1 = "Visor de entradas 1P",
			MARGIN_INPUTS_P2 = "Visor de entradas 2P",
			MARGIN_LEGEND = "Leyenda de fases",
			MARGIN_SHRINK = "El juego puede reducirse",
			MARGIN_THICK_BOTTOM = "Tamaño del margen inferior",
			MARGIN_THICK_LEFT = "Tamaño del margen izquierdo",
			MARGIN_THICK_RIGHT = "Tamaño del margen derecho",
			MARGIN_THICK_TOP = "Tamaño del margen superior",
			MASH_TIMER = "Mostrar temp. de mash",
			MATCHUP_GO = "Load This Matchup",
			MATCHUP_P1 = "P1 Character",
			MATCHUP_P2 = "P2 Character",
			MIN_PB_INPUTS = "Mín. entradas de PB",
			MOVELIST = "Lista de movimientos",
			MOVE_STRENGTH_TESTING = "Prueba: bug de retroceso de PB ",
			P1_INFINITE_DF = "Dark Force infinito 1P",
			P1_INSTANT_METER_REFILL = "P1 Instant Meter Refill",
			P1_MAX_LIFE = "Vida máx. 1P",
			P1_REFILL_TIMER = "Temporizador de recarga 1P (seg)",
			P1_REVERSAL_LIST = "Lista de Reversal 1P",
			P2_BLOCK_CHANCE = "% de guardia aleatoria 2P",
			P2_INFINITE_DF = "Dark Force infinito 2P",
			P2_INSTANT_METER_REFILL = "P2 Instant Meter Refill",
			P2_MAX_LIFE = "Vida máx. 2P",
			P2_REFILL_TIMER = "Temporizador de recarga 2P (seg)",
			P2_REVERSAL_LIST = "Lista de Reversal 2P",
			P2_REVERSAL_LIST_INITIAL = "Reversals por personaje 2P",
			P2_REVERSAL_STRENGTH = "Fuerza",
			PB_COUNTER = "Mostrar contador de Push Block",
			PB_PUSHBACK_TIMER = "Mostrar temp. de retroceso de PB",
			PB_STATS = "Mostrar estadísticas de PB",
			PB_TIMER = "Mostrar temp. de Push Block",
			PB_TYPE = "Tipo de Push Block",
			PROJECTILE_COUNT_LIMITER_TESTING = "Prueba: límite de proyectiles ",
			PURSUIT_INDICATOR = "Mostrar indicador de persecución",
			PUSHBOX_AXIS = "Mostrar centro X del pushbox",
			PUSHBOX_DISTANCE = "Mostrar distancia de pushbox",
			RANDOM_PLAYBACK = "Usar ranura de grabación aleatoria",
			RECORDING_GUI = "GUI de grabación",
			RECORDING_SLOT = "Ranura de grabación",
			REVERSAL_STRENGTH = "Fuerza del Reversal",
			ROLL_DIRECTION = "Levantada",
			SHORT_HOP_COUNTER = "Mostrar contador de short hop",
			TECH_THROWS = "Tech de agarres",
			TEST_AUTO_GUARD_SELECT = "Selección libre de auto-guardia",
			TEST_BATS_PER_GAME = "Bats por partida",
			TEST_DAMAGE_LEVEL = "Nivel de daño",
			TEST_DIFFICULTY = "Dificultad",
			TEST_Y_FLIP = "Voltear pantalla verticalmente",
			THROW_INVULN_TIMER = "Mostrar temp. de invuln. a agarres",
			TRUE_REVERSAL = "Reversal exacto",
			USE_CHARACTER_SPECIFIC_SLOTS = "Usar ranuras por personaje",
			USE_RECORDING_SAVESTATE = "Usar savestate al grabar",
			VIDEO_HIDE_BACKGROUND = "Ocultar fondo",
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
			VIDEO_HIDE_SPRITES = "Ocultar luchadores + HUD",
			VIDEO_SHOW_EVERYTHING = "Show Everything"
		},
		widget = {
			BUTTON_VALIDATE_LEGEND = "LP: Confirmar",
			NO = "no",
			RESET_DEFAULT_LEGEND = "MP: Restablecer",
			TEXTFIELD_EDIT_LEGEND = "LP/Derecha: Sig.   MP/Izquierda: Ant.   LK: Salir",
			TEXTFIELD_IDLE_LEGEND = "LP: Editar   MP: Restablecer",
			YES = "sí"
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
		STATE_BEGIN = "inicio",
		STATE_END = "fin",
		TIMESTAMP_FORMAT = "ciclo %d; frame %d (tick %d):"
	},
	tech_hit_inputs = {
		TECH_HIT = "TECH HIT"
	},
	timers = {
		CURSE_LABEL = "Maldición",
		FRAMES_SUFFIX = "F",
		INVULN_LABEL = "Inv.",
		MASH_LABEL = "Mash",
		MOVE_STRENGTH_ES = "ES",
		MOVE_STRENGTH_HEAVY = "Fuerte",
		MOVE_STRENGTH_MEDIUM = "Medio",
		MOVE_STRENGTH_NONE_LIGHT = "Ninguno / Débil",
		OPPONENT_OK = "Rival OK",
		P1_LAST_HIT_BY_PREFIX = "1P golpeado por última vez : ",
		P1_PUSHBACK_TIMER_PREFIX = "Valor temp. retroceso 1P   : ",
		P2_LAST_HIT_BY_PREFIX = "2P golpeado por última vez : ",
		P2_PUSHBACK_TIMER_PREFIX = "Valor temp. retroceso 2P   : ",
		PB_LABEL = "PB",
		PB_PUSHBACK_LABEL = "Retroceso PB",
		PLAYER_OK = "Jugador OK",
		PROJECTILE_ALLOCATION_PREFIX = "Valor de asignación de proyectil: ",
		PURSUIT_OK = "Persec. OK",
		THROW_INVULN_LABEL = "Inv. agarre"
	},
	utilities = {
		DEBUG_JSON_NOT_FOUND = "No se encontró el archivo json \"%s\" : %s",
		DEBUG_SAVE_FAILED = "Error: No se pudieron guardar los ajustes de entrenamiento en \"%s\""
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
			ANY_ATTACK = "Cualquier ataque",
			KICK = "Patada",
			KK = "KK",
			PP = "PP",
			PUNCH = "Puño",
			TAUNT = "Provocación"
		},
		ui = {
			ATE_PROJECTILE_PREFIX = "Proyectil comido: ",
			BUBBLE_PREFIX = "Burbuja ",
			CURSED_PREFIX = "MALDITO ",
			DARKFORCE_TIMER_PREFIX = "Temp. Dark Force: ",
			MASH_PREFIX = "Mash: ",
			METER_PREFIX = "Medidor: ",
			PLACE_PREFIX = "Posición: ",
			PROJECTILE = "Proyectil",
			RED_LIFE_PREFIX = "Vida roja: ",
			TAUNTS_PREFIX = "Provocaciones: ",
			TIMER_PREFIX = "Temporizador: ",
			WHITE_LIFE_PREFIX = "Vida blanca: "
		}
	}
}
