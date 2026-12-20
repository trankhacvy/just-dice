extends Node
## Game data, edit by hand.
## Demo build: only the first 2 zones (10 foes).

const FACES := {
	"kiem": {
		"n": "Kiếm",
		"i": "kiem",
		"c": "atk",
		"v": 6,
		"up": 2,
		"col": "#FF0004"
	},
	"phep": {
		"n": "Phép thuật",
		"i": "phep",
		"c": "mag",
		"v": 4,
		"up": 2,
		"col": "#00BA79"
	},
	"khien": {
		"n": "Khiên",
		"i": "khien",
		"c": "def",
		"v": 5,
		"up": 2,
		"col": "#1D4A9E"
	},
	"hoi": {
		"n": "Hồi máu",
		"i": "hoi",
		"c": "heal",
		"v": 8,
		"up": 3,
		"col": "#1D9E53"
	},
	"hut": {
		"n": "Hút máu",
		"i": "hut",
		"c": "atk",
		"v": 3,
		"up": 1,
		"col": "#8E0038"
	},
	"xu": {
		"n": "Xu",
		"i": "xu",
		"c": "gold",
		"v": 2,
		"up": 1,
		"col": "#FFA310"
	},
	"set": {
		"n": "Sét",
		"i": "set",
		"c": "ctl",
		"v": 2,
		"up": 0.25,
		"col": "#FF6200"
	},
	"choang": {
		"n": "Gây choáng",
		"i": "choang",
		"c": "ctl",
		"v": 30,
		"up": 10,
		"col": "#B5A000"
	},
	"doc": {
		"n": "Độc",
		"i": "doc",
		"c": "poi",
		"v": 3,
		"up": 1,
		"col": "#5E8E00"
	},
	"clover": {
		"n": "Cỏ bốn lá",
		"i": "clover",
		"c": "luck",
		"v": 0,
		"up": 0,
		"col": "#C2006B"
	},
	"bomb": {
		"n": "Bom",
		"i": "bom",
		"c": "boom",
		"v": 0,
		"up": 0,
		"col": "#441D9E"
	},
	"blank": {
		"n": "Trắng",
		"i": "blank",
		"c": "none",
		"v": 0,
		"up": 0,
		"col": "#d6cfc0"
	},
	"curse": {
		"n": "Xui",
		"i": "xui",
		"c": "bad",
		"v": 0,
		"up": 0,
		"col": "#6b5d52"
	},
	"daodoc": {
		"n": "Dao tẩm độc",
		"i": "daodoc",
		"c": "atk",
		"v": 4,
		"up": 1,
		"col": "#5E8E00"
	},
	"bua": {
		"n": "Búa chiến",
		"i": "bua",
		"c": "ctl",
		"v": 5,
		"up": 2,
		"col": "#B5A000"
	},
	"dua": {
		"n": "Quyền trượng Mắt",
		"i": "dua",
		"c": "mag",
		"v": 5,
		"up": 2,
		"col": "#00BA79"
	},
	"bien": {
		"n": "Cuộn bùa biến hình",
		"i": "bien",
		"c": "atk",
		"v": 3,
		"up": 1,
		"col": "#C2006B"
	},
	"chieng": {
		"n": "Tù và vang",
		"i": "chieng",
		"c": "mag",
		"v": 3,
		"up": 1,
		"col": "#0090B5"
	},
	"chuy": {
		"n": "Chùy gai",
		"i": "chuy",
		"c": "atk",
		"v": 12,
		"up": 3,
		"col": "#8E0000"
	},
	"tangphep": {
		"n": "Sách phép",
		"i": "tangphep",
		"c": "buff",
		"v": 50,
		"up": 10,
		"col": "#3AA8FF"
	},
	"tangvl": {
		"n": "Bia sấm",
		"i": "tangvl",
		"c": "buff",
		"v": 50,
		"up": 10,
		"col": "#E8392F"
	}
}

const POOL := [
	"kiem",
	"phep",
	"khien",
	"hoi",
	"hut",
	"xu",
	"set",
	"bua",
	"doc",
	"clover",
	"bomb",
	"daodoc",
	"dua",
	"bien",
	"chieng",
	"chuy",
	"tangphep",
	"tangvl"
]
## Face groups opened by each win, in order (the first three from the HTML game, Stun swapped for
## the Sledgehammer, then the Godot-only faces one at a time).
const UNLOCKS := [
	[
		"bomb",
		"phep"
	],
	[
		"hoi",
		"hut",
		"set"
	],
	[
		"bua",
		"doc",
		"clover"
	],
	[
		"daodoc"
	],
	[
		"dua"
	],
	[
		"bien"
	],
	[
		"chieng"
	],
	[
		"chuy"
	],
	[
		"tangphep",
		"tangvl"
	]
]
const STARTER := [
	"kiem",
	"khien",
	"kiem",
	"xu",
	"hoi",
	"khien"
]
const BOMB_R := [
	1.6,
	2.3,
	3.1,
	4
]
const MAX_BOMB_FACES := 3
const MAX_BLASTS := 6
const POISON_T := 4
const POISON_MAX := 3

## t: T1/T2/T3 fight, E1/E2 elite, B boss, F final. p = moves, p2 = moves on the 2nd bar.
## Passives: pr, thorns, regen, steal, hidden, bet, bars, block, buff.
const FOES := {
	"doi": {
		"t": "T1",
		"n": "Kẻ Đói",
		"a": "doi",
		"hp": 30,
		"raw": 1,
		"p": [
			[
				"atk",
				7
			],
			[
				"magic",
				6
			]
		],
		"q": "Kẻ Đói. Từng là người, rồi ăn quả cây đỏ. Nó xen phép với đòn thường, giáp không đỡ được phép. Đánh nhanh trước khi nó ăn cô."
	},
	"muoi": {
		"t": "T1",
		"n": "Đàn Quạ Mắt Đỏ",
		"a": "muoi",
		"hp": 32,
		"p": [
			[
				"multi",
				3,
				3
			],
			[
				"atk",
				7
			],
			[
				"def",
				5
			]
		],
		"q": "Quạ của Người Giữ Rừng. Chúng đang nhìn cô như nhìn bữa trưa. Mổ nhiều lần, mỗi lần một ít: giáp đỡ tốt đấy."
	},
	"gian": {
		"t": "T1",
		"n": "Rết Xương",
		"a": "gian",
		"hp": 40,
		"p": [
			[
				"atk",
				5
			],
			[
				"multi",
				4,
				2
			],
			[
				"atk",
				7
			]
		],
		"q": "Rết Xương, bò ra từ đống xương không ai chôn. Không có linh hồn, nên cũng không biết sợ. Tôi thì có, tôi sợ hộ cô."
	},
	"quat": {
		"t": "T1",
		"n": "Bù Nhìn Không Mùa",
		"a": "quat",
		"hp": 46,
		"p": [
			[
				"atk",
				7
			],
			[
				"buff",
				2
			],
			[
				"multi",
				3,
				3
			]
		],
		"q": "Bù Nhìn Không Mùa. Kẻ duy nhất từng từ chối gieo xúc xắc. Đừng để nó gọi quạ lâu, nó mạnh dần lên đấy."
	},
	"chutro": {
		"t": "B",
		"n": "Mụ Giữ Cầu",
		"a": "chutro",
		"bars": 2,
		"hp": 48,
		"steal": 6,
		"p": [
			[
				"atk",
				12
			],
			[
				"def",
				10
			],
			[
				"multi",
				7,
				2
			],
			[
				"atk",
				14
			]
		],
		"p2": [
			[
				"rob",
				8
			],
			[
				"atk",
				15
			],
			[
				"multi",
				6,
				3
			],
			[
				"buff",
				3
			]
		],
		"q": "Mụ Giữ Cầu. Thu phí qua cầu ba trăm năm, chưa giảm giá lần nào. Mụ móc xu của cô, hạ mụ thì lấy lại được.",
		"q2": "Mụ rút sổ thu phí ra rồi. Giữ chặt túi xu."
	},
	"hoadon": {
		"t": "T1",
		"n": "Đèn Lồng Lạc",
		"a": "hoadon",
		"hp": 30,
		"p": [
			[
				"magic",
				6
			],
			[
				"atk",
				8
			],
			[
				"def",
				6
			]
		],
		"q": "Đèn Lồng Lạc. Người gác đêm chết rồi, cái đèn vẫn đi tuần. Siêng hơn khối người sống. Lửa của nó là phép, giáp vô dụng."
	},
	"voinuoc": {
		"t": "T1",
		"n": "Hồn Giếng",
		"a": "voinuoc",
		"hp": 30,
		"p": [
			[
				"magic",
				5
			],
			[
				"magic",
				5
			],
			[
				"def",
				7
			]
		],
		"q": "Hồn Giếng. Làng này ném cô bé xuống giếng để đổi lấy vàng. Cô bé không quên. Hai đòn phép liền, chuẩn bị máu đi."
	},
	"mi": {
		"t": "T1",
		"n": "Gã Đào Mộ",
		"a": "mi",
		"hp": 26,
		"p": [
			[
				"def",
				6
			],
			[
				"atk",
				7
			],
			[
				"atk",
				8
			]
		],
		"q": "Gã Đào Mộ. Hắn đào mộ cho cả làng, giờ đang đo cô. Hắn thủ trước rồi mới đánh, tranh thủ lúc đó mà dồn đòn."
	},
	"soikeo": {
		"t": "E1",
		"n": "Bà Đồng Mù",
		"a": "soikeo",
		"hp": 68,
		"bet": 1,
		"p": [
			[
				"atk",
				10
			],
			[
				"buff",
				3
			],
			[
				"atk",
				12
			],
			[
				"def",
				10
			]
		],
		"q": "Bà Đồng Mù đoán lượt gieo của cô. Đoán đúng thì bà mạnh lên, sai thì ăn đòn đau. Và đừng nghe bà nói nhảm về chuyện bộ xúc xắc này qua tay bao nhiêu người."
	},
	"heo": {
		"t": "B",
		"n": "Thị Trưởng Béo",
		"a": "heo",
		"bars": 2,
		"hp": 75,
		"steal": 6,
		"p": [
			[
				"rob",
				10
			],
			[
				"atk",
				14
			],
			[
				"def",
				16
			]
		],
		"p2": [
			[
				"multi",
				8,
				3
			],
			[
				"rob",
				15
			],
			[
				"heal",
				15
			]
		],
		"q": "Thị Trưởng Béo. Bán cả làng đổi lấy vàng, giờ ngồi trên đống vàng ấy một mình. Hắn móc túi cô, hạ hắn thì trả lại hết.",
		"q2": "Hắn bắt đầu nhai vàng để hồi máu. Kinh tởm. Và hiệu quả. Dồn đòn đi!"
	}
}

const ZONES := [
	{
		"n": "Bìa Rừng",
		"keys": [
			"doi",
			"muoi",
			"gian",
			"quat",
			"chutro"
		]
	},
	{
		"n": "Làng Tro",
		"keys": [
			"hoadon",
			"voinuoc",
			"mi",
			"soikeo",
			"heo"
		]
	}
]

const CHARS := [
	{
		"id": "bao",
		"n": "Rowan",
		"tag": "Mặc định",
		"i": "kiem",
		"hp": 50,
		"luck": 0,
		"dice": 3,
		"set": [
			[
				"kiem",
				"khien",
				"xu",
				"kiem",
				"khien",
				"xu"
			],
			[
				"kiem",
				"khien",
				"xu",
				"kiem",
				"khien",
				"xu"
			],
			[
				"kiem",
				"khien",
				"xu",
				"kiem",
				"khien",
				"xu"
			]
		]
	},
	{
		"id": "gacha",
		"n": "Trùm gacha",
		"tag": "Liều ăn nhiều",
		"i": "clover",
		"locked": 1,
		"need": "chutro",
		"hp": 45,
		"luck": 2,
		"dice": 3,
		"clover": 1
	},
	{
		"id": "lucky",
		"n": "Chúa tể vận may",
		"tag": "Combo",
		"i": "star",
		"locked": 1,
		"need": "heo",
		"hp": 40,
		"luck": 5,
		"dice": 3
	},
	{
		"id": "dealer",
		"n": "Nhà cái về hưu",
		"tag": "Nhiều xúc xắc",
		"i": "dice",
		"locked": 1,
		"need": "nganhang",
		"hp": 55,
		"luck": 1,
		"dice": 4
	}
]

const META := [
	{
		"id": "dice",
		"n": "Thêm xúc xắc",
		"i": "dice",
		"max": 2,
		"cost": [
			30,
			60
		],
		"sub": "Mỗi cấp thêm 1 viên xúc xắc, tối đa 5 viên"
	},
	{
		"id": "hp",
		"n": "Máu tối đa",
		"i": "heart",
		"max": 5,
		"cost": [
			5,
			10,
			10,
			20,
			25
		],
		"sub": ""
	},
	{
		"id": "phys",
		"n": "Sát thương vật lý",
		"i": "kiem",
		"max": 5,
		"cost": [
			5,
			10,
			15,
			20,
			25
		],
		"sub": "Kiếm, Hút máu, Súng"
	},
	{
		"id": "pierce",
		"n": "Sát thương phép",
		"i": "phep",
		"max": 5,
		"cost": [
			5,
			10,
			15,
			20,
			25
		],
		"sub": "Phép thuật, Độc, Gậy xanh"
	},
	{
		"id": "heal",
		"n": "Hồi máu",
		"i": "hoi",
		"max": 5,
		"cost": [
			5,
			10,
			10,
			20,
			25
		],
		"sub": "Mặt Hồi máu, cháo hành"
	},
	{
		"id": "discount",
		"n": "Giảm giá chợ phiên",
		"i": "market",
		"max": 5,
		"cost": [
			5,
			10,
			15,
			20,
			25
		],
		"sub": ""
	},
	{
		"id": "luck",
		"n": "Vận may",
		"i": "star",
		"max": 5,
		"cost": [
			10,
			10,
			20,
			25,
			35
		],
		"sub": "Lượt chưa ra bộ ba có thể được xoay thành bộ ba, nếu ít nhất 3 viên có chung một loại mặt"
	},
	{
		"id": "reroll",
		"n": "Làm mới chợ miễn phí",
		"i": "refresh",
		"max": 3,
		"cost": [
			10,
			20,
			30
		],
		"sub": "Dùng trước lượt trả phí"
	},
	{
		"id": "gold",
		"n": "Thêm xu kiếm được",
		"i": "xu",
		"max": 5,
		"cost": [
			5,
			10,
			15,
			20,
			25
		],
		"sub": "Mặt Xu và tiền thắng trận"
	}
]

const GEMS := {
	"fight": 2,
	"elite": 5,
	"boss": 15,
	"final": 25
}
const KIND_OF := {"T1": "fight", "T2": "fight", "T3": "fight", "E1": "elite", "E2": "elite", "B": "boss", "F": "final"}

## Fight order: one entry per fight, {k = foe key, zone = zone index}.
var route: Array = []


func _init() -> void:
	for zi in ZONES.size():
		for k in ZONES[zi]["keys"]:
			route.append({"k": k, "zone": zi})
