-- GENERATED FILE -- do not edit by hand.
-- Regenerate with: lua tools/build_locales.lua
-- Source: strings_en.lua (English) + locales/<code>.lua (overrides).

return {
	combo_tracker = {
		DAMAGE_PREFIX = "Damage: ",
		HITS_PREFIX = "Hits: "
	},
	cps2_hitboxes = {
		DEBUG_GOT_BOXES = "判定取得...",
		DEBUG_HITBOX_RIGHT = "攻撃判定 右",
		DEBUG_HURTBOX_LEFT = "くらい判定 左",
		DEBUG_P2_HURTBOX = "2P くらい判定",
		DEBUG_UNSUPPORTED_GAME = "非対応ゲーム: ",
		DISTANCE_PREFIX = "距離: "
	},
	framedata = {
		DEBUG_DISABLING_FRAMESKIP = "* フレームスキップ無効化",
		DEBUG_DISABLING_PROJ_SLOWDOWN = "* 飛び道具スローダウン無効化",
		HEADER = "発生	攻撃硬直	のけぞり	フレーム有利	ヒットストップ",
		NOT_PREPARED_PREFIX = "未対応: ",
		NOT_PREPARED_SUFFIX = " のフレームデータ"
	},
	game_scale = {
		FIT_TO_WINDOW = "fit to window",
		FIT_TO_WINDOW_CLAMPED = "fit to window (no whole multiple fits)"
	},
	guard_cancel = {
		DEBUG_ONE_FRAME_SPECIAL_COUNTER = "1F必殺カウンター実行中",
		DEBUG_ONE_FRAME_SPECIAL_REV = "1F必殺リバーサル実行中",
		DEBUG_QUEUE_CA_SUFFIX = " - カウンター予約",
		NO_FREQUENCY_SET = "ガードアクションを実行しません。頻度が設定されていません"
	},
	gui_register = {
		CONTROLS_HELP = "Open Input --> Map Game Inputs --> Luaホットキー1をメニューボタンに設定\
Volume Upでダミー録画    Volume Downで再生 \
Luaホットキー4でいつでもCSSに戻る",
		SELECTED_STAGE_PREFIX = "選択ステージ: "
	},
	health_and_meter = {
		RED_DMG_PREFIX = "赤ダメージ: ",
		TOTAL_DMG_PREFIX = "合計ダメージ: ",
		WHITE_DMG_PREFIX = "白ダメージ: "
	},
	hud = {
		ATK_DASH_GAP_HEADER = "攻撃\
→\
ダッシュ\
間隔",
		CONTROLLING_P1 = "操作中: 1P",
		CONTROLLING_P2 = "操作中: 2P",
		DASH_ATK_EVENT_FORMAT = "%dF %dT",
		DASH_ATK_HEADER = "ダッシュ\
攻撃",
		DASH_INTERVAL_HEADER = "ダッシュ\
間隔",
		DASH_LENGTH_HEADER = "ダッシュ\
長さ",
		FRAME_GAP_HEADER = "フレーム差",
		IAD_HEIGHT_AVG_PREFIX = "IAD高さ 平均:",
		JUMP_IN_FRAMES_PREFIX = "飛び込みフレーム: ",
		PAUSED = ": 一時停止",
		PB_COUNT_PREFIX = "PB回数: ",
		PB_FAIL_PREFIX = "失敗: ",
		PB_PASS_PREFIX = "成功: ",
		PB_TOTAL_PREFIX = "合計: ",
		PLAYING = ": 再生中",
		RECORDING = ": 録画中",
		RECORDING_WHILE_PLAYING = ": 再生中に録画",
		SHORT_HOPS_PREFIX = "ショートホップ: ",
		SHORT_HOPS_ZERO = "ショートホップ: 0",
		SHORT_HOP_FROWNY = ":(",
		SHORT_HOP_SMILEY = ":)",
		SLOT_PREFIX = "スロット ",
		TRI_DIST_PREFIX = "三角距離: ",
		UBK_BOTH = "両方",
		UBK_CROUCHING = "しゃがみ",
		UBK_NONE = "UBK不可",
		UBK_STANDING = "立ち",
		X_DIST_PREFIX = "X距離: ",
		Y_DIST_PREFIX = "Y距離: "
	},
	input_display = {
		DEBUG_BUTTON_SUFFIX = "ボタン",
		DEBUG_GENERIC = "汎用入力表示",
		DEBUG_GENERIC_PREFIX = "汎用入力表示: ",
		DEBUG_NO_JOYSTICK = "、ジョイスティックなし",
		DEBUG_PLAYER_SUFFIX = "人用, ",
		DEBUG_UNABLE_TO_OPEN_PREFIX = "警告: 開けません '",
		DEBUG_UNABLE_TO_OPEN_SUFFIX = "'"
	},
	macro = {
		CANCELED_PLAYBACK_PREFIX = "再生をキャンセル フレーム ",
		CONVERTED_PREFIX = "変換しました ",
		DEFAULT_LONGLINE = "デフォルトの longline を使用: 60",
		DEFAULT_LONGPRESS = "デフォルトの longpress を使用: 10",
		DEFAULT_LONGWAIT = "デフォルトの longwait を使用: 4",
		DESYNC_WARNING = "このエミュレータではマクロ中にセーブをロードするとデシンクします。",
		ERROR_UNABLE_TO_OPEN_PREFIX = "エラー: 開けません '",
		ERR_MACRO_MISMATCH_PREFIX = "エラー: ロードしたマクロが現在のマクロと一致しません フレーム ",
		ERR_NO_MACRO_DATA = "エラー: ロードした状態にマクロデータがありません",
		FOR_PLAYBACK = "再生用。",
		FOR_RECORDING = "録画用。",
		FRAMES_PAREN_SUFFIX = " frames)",
		FRAMES_TO = "フレームを次へ ",
		FRAMES_WORD = "フレーム。",
		GENERIC_BUTTON_SUFFIX = "ボタン",
		GENERIC_JOYSTICK_MID = " ジョイスティック, ",
		GENERIC_MODULE_PREFIX = "汎用モジュール: ",
		GENERIC_NO = "なし",
		GENERIC_NO_STICK_OR_BUTTONS = "汎用モジュール: スティックもボタンも見つかりません",
		GENERIC_PLAYER_SUFFIX = "人用, ",
		GENERIC_WAY = "方向",
		INCREMENTAL_WAIT_MID = "; 増分ウェイト: ",
		IN_INCREMENTAL_WAIT_MODE = " 増分ウェイトモード",
		IN_LOOP_MODE = " ループモード",
		LOADED_FROM_SLOT = "スロットからロード",
		LOOP_MODE_PREFIX = "ループモード: ",
		MACRO_FINISHED = "マクロの再生が終了しました。",
		MACRO_PLAYING_PREFIX = "マクロ再生中: ",
		MACRO_RECORDING_PREFIX = "マクロ録画中: ",
		NOW_PLAYING_PREFIX = "再生中 ",
		NO_HOTKEY_DEFINED = "* ホットキー未定義 ",
		NO_SLOTS_SELECTED = "ランダム再生用のスロットが選択されていません",
		OFF = "オフ",
		ON = "オン",
		OPEN_PAREN = " (",
		PAUSE_MODE_PREFIX = "再生後の一時停止モード: ",
		PERIOD = ".",
		PRESS_MID = "' ",
		PRESS_PREFIX = "* 押す '",
		QUOTE_SUFFIX = "'",
		RECORDED_PREFIX = "録画しました ",
		RESAVE_HINT = "問題を避けるため、スクリプト実行中かつアイドル状態でこのセーブステートを保存し直してください。",
		RESUMED_FROM_FRAME_PREFIX = "再開しました フレーム ",
		SAVED_PROGRESS = "スロットに進行状況を保存",
		SAVESTATE_NO_FRAMECOUNT_PREFIX = "セーブステート ",
		SAVESTATE_NO_FRAMECOUNT_SUFFIX = " にフレームカウントデータがありません。このマクロは正しく再生されない可能性があります!",
		STARTED_RECORDING = "録画を開始しました。",
		STOPPED_AT_WAIT_PREFIX = "ウェイト値で停止 = ",
		STOPPED_LOOPING_PREFIX = "ループ再生を停止 フレーム ",
		STOPPED_NO_INPUT_PREFIX = "録画停止: 入力がありませんでした ",
		STOPPED_ZERO_FRAMES = "0フレームで録画を停止しました。",
		SYMBOL_COMMAND_HEADER = "シンボル:	コマンド:",
		TO_MID = " を次へ ",
		TO_TOGGLE_LOOP = "ループモードの切り替え、またはウェイト増分の調整。",
		TO_TOGGLE_PAUSE = "再生後の一時停止を切り替え。",
		WAIT_CONSTANT = " (一定)",
		WAIT_DECREASING = " (減少)",
		WAIT_INCREASING = " (増加)",
		WARN_FRAME_MID = ", フレーム ",
		WARN_LINE_PREFIX = "警告 (行 ",
		WARN_LINE_SUFFIX = "):",
		WARN_PREFIX = "警告:",
		WARN_RESERVED_MAPPED_MID = "' が次に割り当てられています '",
		WARN_RESERVED_MAPPED_PREFIX = "警告: 予約文字 '",
		WARN_RESERVED_MAPPED_SUFFIX = "'.",
		WARN_RESERVED_PART_MID = "' は次のシンボルの一部です '",
		WARN_RESERVED_PART_SUFFIX = "' シンボル。",
		WARN_SYMBOL_MID = "' ('",
		WARN_SYMBOL_PREFIX = "警告: シンボル '",
		WARN_SYMBOL_SUFFIX = "') は1文字にしてください。",
		WARN_UNABLE_TO_OPEN_PREFIX = "警告: 開けません '",
		WHILE_PLAYING_FRAME = "再生中 フレーム",
		WHILE_RECORDING_FRAME = "録画中 フレーム"
	},
	menu = {
		categories = {
			DISPLAY = "表示",
			ETC = "その他",
			GAUGE = "ゲージ",
			MARGINS = "余白",
			MATCHUP = "Matchup",
			PLAYER = "プレイヤー",
			RECORDING = "録画",
			TEST_MENU = "テストメニュー",
			VIDEO = "映像"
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
				"なし",
				"後ろ下",
				"下",
				"前下",
				"後ろ",
				"前",
				"後ろ上",
				"上",
				"前上"
			},
			GC_BUTTON = {
				"なし",
				"パンチ",
				"キック",
				"3パンチ",
				"3キック"
			},
			GUARD = {
				"なし",
				"立ちガード",
				"オートガード",
				"オールガード"
			},
			GUARD_ACTION_TYPE = {
				"なし",
				"ガードキャンセル",
				"プッシュブロック",
				"リバーサル - キャラ別",
				"リバーサル - 録画",
				"リバーサル - 指定",
				"カウンター - キャラ別",
				"カウンター - 指定",
				"カウンター - 録画",
				"PB録画"
			},
			INPUT_EVENT_TYPE = {
				"なし",
				"ガードキャンセル",
				"プッシュブロック"
			},
			LANGUAGE = {
				"English",
				"Japanese",
				"Spanish",
				"Portuguese",
				"French"
			},
			MARGIN_PLACE = {
				"デフォルト",
				"左",
				"右",
				"上",
				"下",
				"オフ"
			},
			MARGIN_SHRINK = {
				"デフォルト",
				"縮小を許可",
				"縮小しない"
			},
			MARGIN_THICK = {
				"デフォルト",
				"60 px",
				"90 px",
				"120 px",
				"160 px",
				"200 px",
				"240 px",
				"300 px",
				"自動（内容に合わせる）"
			},
			MIN_PB_INPUTS = {
				"ノーマル",
				"4",
				"5",
				"6"
			},
			PERCENT_5 = {
				"なし",
				"25%",
				"50%",
				"75%",
				"100%"
			},
			PUSH_BLOCK_TYPE = {
				"なし",
				"全て弱(6F)",
				"全て中(6F)",
				"全て強(6F)",
				"昇順(LP,LK,MP,MK,HP,HK)",
				"降順(HP,HK,MP,MK,LP,LK)"
			},
			RECORDING_SLOT = {
				"最後の録画",
				"スロット1",
				"スロット2",
				"スロット3",
				"スロット4",
				"スロット5"
			},
			REVERSAL_STRENGTH = {
				"弱",
				"中",
				"強",
				"ES"
			},
			ROLL_DIRECTION = {
				"なし",
				"前",
				"後ろ",
				"ランダム(全て)",
				"ランダム(左右のみ)"
			},
			SHOW_PUSHBOX_DISTANCE = {
				"オフ",
				"Xのみ",
				"X,Y,三角"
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
				"ゲーム標準",
				"非表示"
			}
		},
		descriptions = {
			ANAK_PROJECTILE_DESC = "アナカリスが食べた飛び道具を選択",
			ATTACK_DASH_GAP_TRAINER_DESC = "攻撃の硬直終了から\
ダッシュ開始までのフレームを表示\
GUIのDash ATK CNCLに表示されます。",
			BGM_ON_DESC = "切り替え時はCSSに戻ってください、でないとBGMが小さくなります(luaホットキー4)",
			BISHAMON_UBK_TRAINER_DESC = "唐草弾やブロックのしゃがみ/立ちガード不能距離かどうかを\
2Pにオーバーレイ表示",
			COMBO_COUNTER_DESC = "Shows a running hit count + damage total while a combo is in progress.\
Known limitation: can't yet tell a real hit from a blocked chip-damage string, so a blocked string may count as hits.",
			COUNTER_ATTACK_BUTTON_DESC = "一般的に使用する技の強度\
方向をなしにすると差し返しに使えます",
			COUNTER_ATTACK_STICK_DESC = "リバーサル/カウンター時に入力する方向。\
これらはリバーサル猶予の後に手動で入力されます\
方向はフレーム完璧から必要入力数ぶん後になります\
一般的にはキャラ別1F必殺技を推奨します",
			DAMAGE_CALC_DESC = "ダメージ計算を表示します。\
ダメージ計算はヒット時に再計算されます",
			DASH_ATTACK_CANCEL_TRAINER_DESC = "ダッシュ開始から\
攻撃開始までのフレームを表示\
GUIのGAP BTW ATK Dashに表示されます。",
			DASH_INTERVAL_TRAINER_DESC = "ダッシュ間の経過フレーム数を表示\
緑が最良! 赤が最悪!",
			DASH_TIME_TRAINER_DESC = "ダッシュしたフレーム数を表示します。\
サスカッチの場合はスマイリーがショートホップ成功を示します。\
緑が最良! 赤が最悪!",
			DISPLAY_HITBOXES_DESC = "1Pと2Pの判定を表示",
			DUMMY_NEUTRAL_DESC = "ダミーがこの方向を入力し続けます。",
			ENABLE_SLOT_DESC = "ランダム録画用にこのスロットを有効化",
			FRAME_DATA_DESC = "フレームデータの内訳を表示。\
ターボ3のフレームスキップの影響を受ける点に注意\
さらにFBNEOは通常1〜2フレームずれます :(\
正確さが必要ならMAME-RR版を使用してください。",
			FRAME_TRAP_TRAINER_DESC = "2Pへのヒットまたはガード間の\
フレーム間隔を表示",
			GAME_SPEED_DESC = "ゲーム速度を変更\
0 = 通常, 1-3 = ターボ1-3",
			GC_BUTTON_DESC_LIST = {
				"GCボタンを選択"
			},
			GC_DELAY_DESC = "このオプションでガードアクションを遅らせます。\
遅めのGCやPB用\
またはジャンプ+ボタン、ダッシュ+ボタンの状況作りに",
			GC_FREQ_DESC = "ガードアクションを行うかをランダム化します",
			GC_TRAINER_DESC = "入力ビューアにGC猶予を表示します。\
緑のGCは猶予開始時、\
赤は実行時または終了時に表示されます。",
			GUARD_ACTION_TYPE_DEFAULT_DESC = "各種カウンターの設定に使用します。",
			GUARD_ACTION_TYPE_DESC_LIST = {
				"ガードアクションを行いません",
				"ダミーが手動でガードキャンセルを入力します。\
遅延オプションで遅めのGCにできます\
頻度オプションでランダム実行にもできます",
				"ダミーが手動でプッシュブロックを入力します。\
種類を選べます、保証L/M/Hは合計12フレームです。\
遅延オプションで遅めのPBにできます\
頻度オプションでランダム実行にもできます",
				"キャラ別必殺技を指定します。\
ダミーが被弾/ガード/起き上がりの後に行います",
				"相手のガード/被弾/起き上がりの後に録画が再生されます。\
再生する録画は「録画」タブで設定できます。\
指定またはランダムが可能です\
タイミングの注意は「トゥルーリバーサル」の説明を参照",
				"ダミーの被弾/ガード/起き上がり後に行う入力を指定します。\
タイミングの注意は「トゥルーリバーサル」の説明を参照",
				"ダミーのガード後に行う動作を指定します。\
タイミングの注意は「トゥルーリバーサル」の説明を参照",
				"相手のガード終了後に録画が再生されます。\
再生する録画は「録画」タブで設定できます。\
指定またはランダムが可能です\
タイミングの注意は「トゥルーリバーサル」の説明を参照",
				"自己責任で使用 (よくクラッシュします)\
キャラ別必殺技を指定します。\
ダミーのガード終了後に行います",
				"プッシュブロック後に録画を再生"
			},
			GUARD_DESC = "オートガードはガード不能セットアップ含め全てをガードします。\
ガードはダミーを1フレーム後ろに入れプロキシブロックにします。\
現在は全ての技には対応していません。",
			HUD_DESC = "体力とゲージの値を表示",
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
			IAD_TRAINER_DESC = "直近数回の空中ダッシュの高さを表示します。\
緑が最良! 赤が最悪!",
			INFINITE_DF_DESC = "ダークフォースタイマーを一定値に固定します。\
解除で終了!",
			INFINITE_TIME_DESC = "Freezes the round timer so the match never times out.",
			INSTANT_METER_REFILL_DESC = "Keeps this player's super meter pinned at max every frame.",
			JUMP_IN_TRAINER_DESC = "2Pの被弾と自キャラの着地のフレーム差を表示します",
			LANGUAGE_DESC = "インターフェイス言語を選択。\
Luaスクリプトの再読み込み後に反映されます。",
			LEI_LEI_STUN_ITEM_DESC = "レイレイが常にスタン道具を投げます",
			LILITH_GPS_DESC = "リリスが行うグルーミーパペットショウを選択。\
0 = ランダム",
			LOOPED_PLAYBACK_DESC = "現在の録画が終わると再生スロットが再生されます\
下のランダム再生スロット有効時にも機能します\
ガードアクションでも同様です",
			MARGIN_INPUTS_P1_DESC = "1Pの入力をどの余白に表示するか。\
デフォルトは1Pが左、2Pが右です。\
オフで列を隠し、その分をゲーム画面に返します。\
両プレイヤーを同じ側に指定すると、その余白に警告が出て拒否されます。どちらか一方を勝手に選ぶことはありません。",
			MARGIN_INPUTS_P2_DESC = "2Pの入力をどの余白に表示するか。\
デフォルトは1Pが左、2Pが右です。\
オフで列を隠し、その分をゲーム画面に返します。\
両プレイヤーを同じ側に指定すると、その余白に警告が出て拒否されます。どちらか一方を勝手に選ぶことはありません。",
			MARGIN_LEGEND_DESC = "フェーズ凡例（フレームバーの色の見方）をどの余白に表示するか。\
デフォルトは下側のバンドです。\
以前はプレイ画面の上に描いていたため小さくせざるを得ませんでしたが、バンドなら何も隠しません。",
			MARGIN_SHRINK_DESC = "余白のためにゲーム画面を縮小してよいか。\
デフォルト（および縮小を許可）は許可します。まず黒帯を使い、足りなければ画面が縮みます。\
縮小しないは画面サイズを維持するので、余白はアスペクト比の都合で元から余っていた黒帯しか使えません。ゲームの縦横比に近いウィンドウでは余白がまったく出ないこともあり、その旨が表示されます。",
			MARGIN_THICK_DESC = "この余白が要求する幅（高さ）。\
デフォルトは入力列の場合は固定幅です。何を押していても、ビューアのモードが何であっても同じ値なので、ゲーム画面のサイズが勝手に変わりません。バンドの場合は publish された内容に合わせます。\
「自動」は入力列を内容に合わせます。狭くなりますが、幅が動きます。\
余白はまず黒帯（レターボックス）を使い、それを使い切ってからゲーム画面の領域を取ります。\
正しく表示できないほど狭い側は中途半端に描かず丸ごと省かれ、要求どおりにできなかった場合は「narrowed」と表示します。",
			MATCHUP_GO_DESC = "Return to character select and load the matchup above.\
The cursors are driven automatically.",
			MATCHUP_P1_DESC = "Character P1 will play in the next matchup",
			MATCHUP_P2_DESC = "Character P2 will play in the next matchup",
			MAX_LIFE_DESC = "最大体力、288 は2ゲージ分",
			MIN_PB_INPUTS_DESC = "テックヒット(プッシュブロック)に必要な最小入力数を設定。\
ノーマル = 3入力（通常通り）",
			MOVELIST_DESC = "キャラ別の技表を表示",
			P2_BLOCK_CHANCE_DESC = "ガードをランダム化",
			P2_REVERSAL_LIST_DESC = "コードで発生させる1Fリバーサルです。入力は行われません。\
注意して使用してください! 例えば投げは弱では出せません\
EXはES値で行ってください",
			P2_REVERSAL_LIST_INITIAL_DESC_LIST = {
				"リバーサルを使う てへ"
			},
			P2_REVERSAL_STRENGTH_DESC = "リバーサルの強度、\
通常のゲーム値を使用してください (例: EX技はEX)",
			PB_COUNTER_DESC = "プッシュブロック猶予中に登録されたPBボタン数を記録します",
			PB_STATS_DESC = "プッシュブロックの成功、失敗、総試行回数を表示します。\
 この機能のオン/オフでデータが0にリセットされます",
			PB_TYPE_DESC_LIST = {
				"プッシュブロックを行いません",
				"弱プッシュブロックを入力します。\
12フレームかかります 例: (lp, 入力なし) x 6 ",
				"中プッシュブロックを入力します。\
12フレームかかります 例: (mp, 入力なし) x 6 ",
				"強プッシュブロックを入力します。\
12フレームかかります 例: (hp, 入力なし) x 6 ",
				"昇順プッシュブロックを入力します。\
6フレームかかります",
				"降順プッシュブロックを入力します。\
6フレームかかります"
			},
			PUSHBOX_AXIS_DESC = "押し判定のX中心を表示",
			PUSHBOX_DISTANCE_DESC = "キャラ間の距離を数値/視覚的に表現します",
			RANDOM_PLAYBACK_DESC = "2通りの使い方があります:\
 1) リバーサル時にランダム再生ファイル\
 2) ループ再生モードで現在の録画が終わると \
    ランダム再生ファイルが再生されます",
			RECORDING_GUI_DESC = "現在の録画状態を表示",
			RECORDING_SLOT_DESC = "再生/録画スロットを選択\
ランダム再生で上書きされます",
			REFILL_TIMER_DESC = "体力ゲージが回復するタイミングを制御します。\
被弾からこの秒数後に発生します",
			ROLL_DIRECTION_DESC = "ダウン時にダミーが受け身を取る方向を決めます",
			SHORT_HOP_COUNTER_DESC = "サスカッチで連続して行った\
ショートホップ数を表示します",
			TECH_THROWS_DESC = "ダミーがこの%で投げ抜けします。",
			TEST_AUTO_GUARD_SELECT_DESC = "キャラクター選択でオートガードを選べるようにします。\
次のキャラクター選択から反映されます。",
			TEST_BATS_PER_GAME_DESC = "筐体テストメニューの1ゲームのバット数。\
難易度と同じ理由で、次の試合から反映されます。",
			TEST_DAMAGE_LEVEL_DESC = "筐体テストメニューのダメージレベル。\
ダメージ計算時に読まれるため、次のヒットから反映されます。",
			TEST_DIFFICULTY_DESC = "筐体テストメニューの難易度。\
次の試合から反映されます（試合開始時に作業用バイトへコピーされるため）。",
			TEST_Y_FLIP_DESC = "画面を上下反転します（筐体のモニターY軸設定）。\
即座に反映されます。",
			TRUE_REVERSAL_DESC = "これをオンにするとトゥルーリバーサルが使われます\
ターボ速度ではトゥルー1Fリバーサルは75%しか成立しません、\
FBNeoのLUA実装の粒度不足のため、他のリバーサル\
動作は最速から約1〜2フレーム遅れます",
			USE_CHARACTER_SPECIFIC_SLOTS_DESC = "オンにすると2Pキャラ別の録画/再生スロットを使用します\
オフの場合はキャラ非依存のスロットを使用します",
			USE_RECORDING_SAVESTATE_DESC = "ベータ! 実験的! (でも動きます!)\
録画時にセーブステートを作成し、再生前にロードします。\
タイミングが重要な練習に使用してください。とても便利!!!!",
			VIDEO_HIDE_BACKGROUND_DESC = "ステージの背景（スクロール3層すべて）を隠します。\
キャラクターと体力ゲージは残ります（どちらもスプライトのため）。\
表示のみの設定です。ゲームメモリは書き換えないので、セーブステートやリプレイには影響しません。\
「ゲーム標準」で元の状態にそのまま戻ります。",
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
			VIDEO_HIDE_SPRITES_DESC = "スプライト面全体を隠します。HUDだけでなくキャラクターも消えます。\
HUDのみを隠す方法はありません（2026-08-06計測：VSAVのオブジェクトはすべて同じ優先度バンドにあり、分離できません）。\
ステージだけを見たいときに使います。\
「ゲーム標準」で元の状態にそのまま戻ります。",
			VIDEO_SHOW_EVERYTHING_DESC = "Put every row in this category back to Game Default, in one press.\
The way out of a black screen: the menu is drawn by the script, not by the emulated hardware, so it is still here however much is hidden.\
Restores through the same path Game Default uses -- exactly the bits this menu cleared, and nothing else."
		},
		labels = {
			ANAK_PROJECTILE = "アナカリス 飛び道具",
			ATTACK_DASH_GAP_TRAINER = "攻撃→ダッシュ間隔表示",
			BGM_ON = "BGM オン",
			BISHAMON_UBK_TRAINER = "ビシャモン UBK表示",
			COMBO_COUNTER = "Show Combo Counter",
			COUNTER_ATTACK_BUTTON = "リバーサル/カウンターボタン",
			COUNTER_ATTACK_STICK = "リバーサル/カウンター入力方向",
			CURSE_TIMER = "呪いタイマー表示",
			DAMAGE_CALC = "ダメージ計算表示",
			DASH_ATTACK_CANCEL_TRAINER = "ダッシュ攻撃キャンセル表示",
			DASH_INTERVAL_TRAINER = "ダッシュ間隔表示",
			DASH_TIME_TRAINER = "ダッシュ時間表示",
			DISPLAY_HITBOXES = "判定表示",
			DUMMY_NEUTRAL = "ポーズ",
			ENABLE_SLOT_1 = "スロット1 有効",
			ENABLE_SLOT_2 = "スロット2 有効",
			ENABLE_SLOT_3 = "スロット3 有効",
			ENABLE_SLOT_4 = "スロット4 有効",
			ENABLE_SLOT_5 = "スロット5 有効",
			FRAME_DATA = "フレームデータ",
			FRAME_TRAP_TRAINER = "フレームトラップ表示",
			GAME_SPEED = "ゲームスピード",
			GC_BUTTON = "ガードキャンセルボタン",
			GC_DELAY = "GC/PB/ダッシュキャンセル遅延",
			GC_FREQ = "ガードアクション頻度",
			GC_TRAINER = "GCトレーナー表示",
			GUARD = "ガード",
			GUARD_ACTION_TYPE = "ガードアクション種類",
			HUD = "HUD",
			HUD_HIDE_P1_FRAME = "P1 Bar Surround",
			HUD_HIDE_P1_GAUGE = "P1 Life Bar",
			HUD_HIDE_P1_NAME = "P1 Name Plate",
			HUD_HIDE_P1_OUTER = "P1 Outer Pair",
			HUD_HIDE_P2_FRAME = "P2 Bar Surround",
			HUD_HIDE_P2_GAUGE = "P2 Life Bar",
			HUD_HIDE_P2_NAME = "P2 Name Plate",
			HUD_HIDE_P2_OUTER = "P2 Outer Pair",
			IAD_TRAINER = "IADトレーナー表示",
			INFINITE_TIME = "Infinite Round Timer",
			INVULN_TIMER = "無敵タイマー表示",
			JUMP_IN_TRAINER = "飛び込みトレーナー表示",
			LANGUAGE = "言語",
			LEI_LEI_STUN_ITEM = "レイレイ 常にスタン道具",
			LILITH_GPS = "グルーミーパペットショウ",
			LOOPED_PLAYBACK = "ループ再生",
			MARGIN_INPUTS_P1 = "1P入力ビューア",
			MARGIN_INPUTS_P2 = "2P入力ビューア",
			MARGIN_LEGEND = "フェーズ凡例",
			MARGIN_SHRINK = "ゲーム画面の縮小",
			MARGIN_THICK_BOTTOM = "下余白の高さ",
			MARGIN_THICK_LEFT = "左余白の幅",
			MARGIN_THICK_RIGHT = "右余白の幅",
			MARGIN_THICK_TOP = "上余白の高さ",
			MASH_TIMER = "連打タイマー表示",
			MATCHUP_GO = "Load This Matchup",
			MATCHUP_P1 = "P1 Character",
			MATCHUP_P2 = "P2 Character",
			MIN_PB_INPUTS = "最小PB入力数",
			MOVELIST = "技表",
			MOVE_STRENGTH_TESTING = "テスト: PB遅延押し戻しバグ ",
			P1_INFINITE_DF = "1P 無限ダークフォース",
			P1_INSTANT_METER_REFILL = "P1 Instant Meter Refill",
			P1_MAX_LIFE = "1P 最大体力",
			P1_REFILL_TIMER = "1P 回復タイマー(秒)",
			P1_REVERSAL_LIST = "1P リバーサルリスト",
			P2_BLOCK_CHANCE = "2P ランダムガード%",
			P2_INFINITE_DF = "2P 無限ダークフォース",
			P2_INSTANT_METER_REFILL = "P2 Instant Meter Refill",
			P2_MAX_LIFE = "2P 最大体力",
			P2_REFILL_TIMER = "2P 回復タイマー(秒)",
			P2_REVERSAL_LIST = "2P リバーサルリスト",
			P2_REVERSAL_LIST_INITIAL = "2P キャラ別リバーサル",
			P2_REVERSAL_STRENGTH = "強度",
			PB_COUNTER = "プッシュブロックカウンタ表示",
			PB_PUSHBACK_TIMER = "PB押し戻しタイマー表示",
			PB_STATS = "PB統計表示",
			PB_TIMER = "プッシュブロックタイマー表示",
			PB_TYPE = "プッシュブロック種類",
			PROJECTILE_COUNT_LIMITER_TESTING = "テスト: 飛び道具数制限 ",
			PURSUIT_INDICATOR = "追撃インジケータ表示",
			PUSHBOX_AXIS = "押し判定X中心表示",
			PUSHBOX_DISTANCE = "押し合い距離表示",
			RANDOM_PLAYBACK = "ランダム録画スロット使用",
			RECORDING_GUI = "録画GUI",
			RECORDING_SLOT = "録画スロット",
			REVERSAL_STRENGTH = "リバーサル強度",
			ROLL_DIRECTION = "起き上がり",
			SHORT_HOP_COUNTER = "ショートホップカウンタ表示",
			TECH_THROWS = "投げ抜け",
			TEST_AUTO_GUARD_SELECT = "オートガード選択可",
			TEST_BATS_PER_GAME = "1ゲームのバット数",
			TEST_DAMAGE_LEVEL = "ダメージレベル",
			TEST_DIFFICULTY = "難易度",
			TEST_Y_FLIP = "画面上下反転",
			THROW_INVULN_TIMER = "投げ無敵タイマー表示",
			TRUE_REVERSAL = "トゥルーリバーサル",
			USE_CHARACTER_SPECIFIC_SLOTS = "キャラ別スロットを使用",
			USE_RECORDING_SAVESTATE = "録画時にセーブステート使用",
			VIDEO_HIDE_BACKGROUND = "背景を隠す",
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
			VIDEO_HIDE_SPRITES = "キャラ+HUDを隠す",
			VIDEO_SHOW_EVERYTHING = "Show Everything"
		},
		widget = {
			BUTTON_VALIDATE_LEGEND = "LP: 決定",
			NO = "いいえ",
			RESET_DEFAULT_LEGEND = "MP: 初期値に戻す",
			TEXTFIELD_EDIT_LEGEND = "LP/右: 次   MP/左: 前   LK: 編集終了",
			TEXTFIELD_IDLE_LEGEND = "LP: 編集   MP: 初期値に戻す",
			YES = "はい"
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
		INPUT_LOG_FORMAT = "サイクル %d; フレーム %d (ティック %d): %d %s",
		STATE_BEGIN = "開始",
		STATE_END = "終了",
		TIMESTAMP_FORMAT = "サイクル %d; フレーム %d (ティック %d):"
	},
	tech_hit_inputs = {
		TECH_HIT = "テックヒット"
	},
	timers = {
		CURSE_LABEL = "呪い",
		FRAMES_SUFFIX = "F",
		INVULN_LABEL = "無敵",
		MASH_LABEL = "連打",
		MOVE_STRENGTH_ES = "ES",
		MOVE_STRENGTH_HEAVY = "強",
		MOVE_STRENGTH_MEDIUM = "中",
		MOVE_STRENGTH_NONE_LIGHT = "なし / 弱",
		OPPONENT_OK = "相手 OK",
		P1_LAST_HIT_BY_PREFIX = "1P 最後に受けた技  : ",
		P1_PUSHBACK_TIMER_PREFIX = "1P 押し戻しタイマー: ",
		P2_LAST_HIT_BY_PREFIX = "2P 最後に受けた技  : ",
		P2_PUSHBACK_TIMER_PREFIX = "2P 押し戻しタイマー: ",
		PB_LABEL = "PB",
		PB_PUSHBACK_LABEL = "PB押し戻し",
		PLAYER_OK = "自分   OK",
		PROJECTILE_ALLOCATION_PREFIX = "飛び道具割当値: ",
		PURSUIT_OK = "追撃  OK",
		THROW_INVULN_LABEL = "投げ無敵"
	},
	utilities = {
		DEBUG_JSON_NOT_FOUND = "jsonファイルが見つかりません \"%s\" : %s",
		DEBUG_SAVE_FAILED = "エラー: トレーニング設定の保存に失敗 \"%s\""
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
			ANY_ATTACK = "任意攻撃",
			KICK = "キック",
			KK = "KK",
			PP = "PP",
			PUNCH = "パンチ",
			TAUNT = "挑発"
		},
		ui = {
			ATE_PROJECTILE_PREFIX = "食べた飛び道具: ",
			BUBBLE_PREFIX = "バブル ",
			CURSED_PREFIX = "呪い ",
			DARKFORCE_TIMER_PREFIX = "ダークフォースタイマー: ",
			MASH_PREFIX = "連打: ",
			METER_PREFIX = "ゲージ: ",
			PLACE_PREFIX = "位置: ",
			PROJECTILE = "飛び道具",
			RED_LIFE_PREFIX = "赤体力: ",
			TAUNTS_PREFIX = "挑発: ",
			TIMER_PREFIX = "タイマー: ",
			WHITE_LIFE_PREFIX = "白体力: "
		}
	}
}
