extends RefCounted
## Lore of every NPC (demo text): 5 passages each, a passage is a few sentences shown one per
## page in the chat box. Pell (npc.gd, kind "story") picks a random other NPC and one random
## passage of theirs to tell before giving a gift. Sometimes (npc.gd WORLD_CHANCE) he tells a
## passage of WORLD instead, gives nothing, and vanishes laughing.

## The world (Gloamwood and the Covenant, cot-truyen.md): 10 passages.
const WORLD := [
	["Gloamwood không có lối vào.", "Người ta chỉ chợt nhận ra mình đã ở trong rừng, và trời thì không bao giờ sáng hẳn."],
	["Ba trăm năm trước, ba thế lực trong rừng đánh nhau gần tận diệt.", "Rồi họ ký Giao Ước: không ai được làm hại ai bằng sức mình, mọi trận đấu phó mặc cho xúc xắc."],
	["Trong rừng, gươm thật chẳng chém đứt nổi một sợi tóc.", "Chỉ thứ gì khắc lên xúc xắc mới thành hiện thực."],
	["Xúc xắc trong rừng có sức mạnh riêng.", "Không ai biết viên đầu tiên từ đâu ra, chỉ biết bộ xúc xắc biết nói luôn tìm được đường tới tay người lạc mới."],
	["Rừng không cho ai chết hẳn.", "Kẻ gục ngã bị nhả ra ở bìa rừng, chỉ còn giữ được vài Mảnh Ký Ức."],
	["Mỗi lần chết, rừng giữ lại một chút của người đó.", "Chết đủ nhiều thì người thành quái. Mọi con quái ngươi gặp đều từng là người lạc."],
	["Kẻ thực thi Giao Ước là Người Giữ Rừng.", "Người ta đồn ai hạ được hắn thì sẽ ra khỏi rừng."],
	["Người ta đồn có lối ra sau ngai Người Giữ Rừng.", "Lạ là chưa ai từng quay lại kể xem lối ra trông thế nào."],
	["Có những điều rừng không cho ai nói ra.", "Kẻ nào cố nói thì lời tắt ngấm giữa chừng, như ngọn nến bị thổi."],
	["Rừng thích sự trùng hợp.", "Ba mặt giống nhau thì nó thưởng, năm mặt giống nhau thì nó nhớ tên ngươi."],
]

const LORE := {
	"shop": [
		["Bà Mags bán mặt xúc xắc và bùa hộ mệnh cho người lạc.", "Bà không hỏi khách từ đâu tới, và mong khách cũng đừng hỏi hàng từ đâu ra."],
		["Bà nhận xu, nhận răng, nhận cả lời hứa.", "Lời hứa thì bà ghi vào một cuốn sổ dày, và chưa ai thấy bà xoá dòng nào."],
		["Ngọn đèn trên quầy của bà cháy bằng mỡ của thứ gì đó không ai dám hỏi.", "Nhưng quanh quầy bà, quái không bao giờ dám lại gần."],
		["Món hàng nào trên kệ cũng từng thuộc về một người lạc.", "Bà lau sạch, đặt tên lại, rồi bán cho người lạc kế tiếp."],
		["Bà nhớ mặt mọi khách hàng, và cả giọng nữa.", "Có lần bà nghe viên xúc xắc của Rowan lên tiếng, rồi bảo: cái giọng này nợ bà ba đồng."],
	],
	"smith": [
		["Thợ Khắc bảo mỗi viên xúc xắc có tính nết riêng.", "Viên nào cũng nhớ những bàn tay từng gieo nó."],
		["Mỗi lần khắc thêm mặt, ông thì thầm với viên xúc xắc.", "Ông bảo phải hỏi nó trước, xem nó có muốn mạnh lên không."],
		["Con dao khắc của ông làm từ răng của Chúa Tể Muông Thú.", "Ông không kể làm sao có được, chỉ bảo đó là một ván cược rất dài."],
		["Ông từng khắc mặt cho một tay cờ bạc lắm mồm.", "Hắn thắng nhiều hơn bất kỳ ai. Rồi một ngày hắn không quay lại nữa."],
		["Ông không bao giờ khắc mặt cho viên xúc xắc biết nói.", "Ông bảo thứ ở trong đó đã chịu đủ rồi."],
	],
	"story": [
		["Pell lạc vào rừng cùng lúc với rất nhiều người khác.", "Giờ chỉ còn mình hắn nhớ tên của tất cả họ."],
		["Pell kể chuyện để khỏi quên mình là ai.", "Mỗi lần gặp lại, câu chuyện của hắn ngắn đi một chút."],
		["Cái túi của Pell đầy quà của người khác nhờ trao lại.", "Phần lớn người nhờ đã thành quái, nhưng hắn vẫn giữ lời."],
		["Pell không gieo xúc xắc nữa.", "Hắn bảo mỗi lần gieo, hắn thấy mình mọc thêm một sợi lông."],
		["Pell là người duy nhất Kẻ Mặc Cả chịu ngồi uống rượu cùng.", "Hai bên ngồi tới sáng, mà ở rừng này thì sáng chẳng bao giờ tới."],
	],
	"doctor": [
		["Bác Sĩ Mỏ Quạ sống trong rừng hai trăm năm mà không hề biến đổi.", "Bà chưa từng gieo xúc xắc lần nào."],
		["Bà khâu vết thương bằng chỉ bện từ tóc người chết.", "Tay người bệnh mà run thì mũi kim đi lệch, và cái giá thì người bệnh tự trả."],
		["Chiếc mặt nạ mỏ quạ của bà nhồi đầy thảo dược.", "Bà bảo trong rừng này, mùi của Giao Ước còn độc hơn mọi thứ dịch bệnh."],
		["Bà là người đầu tiên bị Kẻ Đói cắn.", "Bà sống sót, và từ đó học cách khâu lại mọi vết răng."],
		["Không ai biết bà đến từ đâu, chỉ biết bà luôn có mặt khi máu sắp cạn.", "Có người bảo bà là kẽ hở duy nhất Giao Ước bỏ sót."],
	],
	"weapons": [
		["Hiệp Sĩ Không Đầu từng là hộ vệ của Chúa Tể Muông Thú.", "Ông có mặt ở bàn lúc Giao Ước được ký."],
		["Ông mất đầu vì cố nói ra một điều rừng cấm nói.", "Đến giờ ông vẫn chưa nói được nốt câu ấy."],
		["Ông không bán vũ khí cho người chưa từng thua.", "Kẻ chưa biết đau thì cầm vũ khí chỉ tổ tự hại mình."],
		["Món nào ông bán cũng phải ra tay đúng nhịp mới mạnh.", "Ông bảo vũ khí tốt nhất là một nhịp tim bình tĩnh, dù ông chẳng còn tim."],
		["Ông vẫn đi tìm cái đầu của mình.", "Ông bảo khi tìm được, ông sẽ nói nốt câu còn dang dở."],
	],
	"scammer": [
		["Kẻ Gian Lận luôn cười rất tươi và bắt tay rất chặt.", "Bắt tay xong thì túi xu của ngươi nhẹ hẳn đi."],
		["Hắn tự nhận đã học nghề từ một tay cờ bạc lừng danh.", "Tay ấy chết lâu rồi, nhưng hắn bảo đôi khi vẫn nghe giọng ông ta."],
		["Gian lận là cách duy nhất lách được Giao Ước.", "Nhưng mỗi lần hắn gian lận, rừng lại lấy đi của hắn một thứ. Lần trước là cái bóng."],
		["Hắn sợ nhất Bác Sĩ Mỏ Quạ, vì bà nhìn thấu mọi lời nói dối.", "Thấy bóng bà là hắn lủi vào bụi gai."],
		["Người ta kể hắn từng lừa được cả Kẻ Mặc Cả một lần.", "Kẻ Mặc Cả đến giờ vẫn đi tìm, còn hắn thì chưa ngừng chạy."],
	],
	"devil": [
		["Kẻ Mặc Cả ngồi dưới gốc cây treo cổ ở ngã ba đường.", "Hắn thích nhất những kẻ không biết nên rẽ lối nào."],
		["Hắn không bao giờ nói dối, hắn chỉ nói thiếu một nửa.", "Nửa còn lại thường là cái giá phải trả."],
		["Con xúc xắc xấu của hắn mang lời nguyền của mọi ván hắn từng thắng.", "Ai cầm nó lâu ngày sẽ bắt đầu tự hại mình."],
		["Hắn muốn Giao Ước vỡ, vì khi đó hắn được tự do.", "Hắn sẽ giúp ngươi, nhưng không bao giờ vì ngươi."],
		["Ngày xưa hắn cũng là một người chơi xúc xắc như ngươi.", "Hắn thua một ván quá lớn, rồi ở lại rừng mãi mãi."],
	],
	"mystery": [
		["Cửa Hàng Không Chủ chỉ hiện ra giữa những gốc cây cổ nhất.", "Không ai đứng quầy, chỉ có một giọng nói trầm như tiếng gỗ nứt."],
		["Giọng nói không bao giờ mặc cả.", "Nó biết ngươi cần gì trước cả khi ngươi biết."],
		["Hàng trong cửa hàng không bao giờ bị mua hết.", "Mua một món thì một món khác mọc lên chỗ cũ, như cây đâm chồi."],
		["Có người nói giọng nói ấy là của Rừng Già.", "Bên thứ ba ký Giao Ước, và là bên duy nhất chưa từng rời khỏi rừng."],
		["Cửa hàng không nhận xu của kẻ đã gian lận.", "Kẻ Gian Lận thử một lần, và từ đó không tìm lại được đường tới đây."],
	],
}
