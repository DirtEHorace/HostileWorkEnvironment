extends RefCounted

const SAVE_PATH := "user://personnel.cfg"
const FIELDS := {
	"Haircut": ["Side part", "Buzz cut", "Bun", "Bald"],
	"Shirt": ["Button-down", "Polo", "Rolled sleeves"],
	"Shirt color": ["Slate", "Ivory", "Rose", "Sage", "Blue"],
	"Tie": ["Burgundy", "Navy", "None"],
	"Jacket": ["None", "Charcoal", "Navy"],
	"Pants": ["Slacks", "Chinos", "Wide leg"],
	"Pants color": ["Charcoal", "Khaki", "Navy", "Olive"],
	"Shoes": ["Oxfords", "Sneakers", "Loafers"],
	"Shoe color": ["Black", "Brown", "White"],
	"Desk finish": ["Walnut", "Oak", "Graphite"],
	"Nameplate": ["None", "Brass", "Slate"],
	"Desk accessory": ["None", "Plant", "Mug"],
}
const DRESS_FIELDS := 9
const SHIRTS := [Color("8795a5"), Color("e3d9c4"), Color("b77f8a"), Color("8d9885"), Color("517ba0")]
const PANTS := [Color("232a36"), Color("9d8661"), Color("354760"), Color("626849")]
const SHOES := [Color("1d2025"), Color("664634"), Color("ddd9cb")]
const JACKETS := [Color.TRANSPARENT, Color("34373e"), Color("2f415e")]
const FINISHES := [Color("864a32"), Color("b68e57"), Color("4f4e50")]


static func clean(value: Variant) -> PackedByteArray:
	var choices := PackedByteArray()
	var fields := FIELDS.values()
	choices.resize(fields.size())
	if value is PackedByteArray:
		for i in mini(value.size(), fields.size()):
			if value[i] < fields[i].size():
				choices[i] = value[i]
	return choices


static func load_profile() -> PackedByteArray:
	var file := ConfigFile.new()
	file.load(SAVE_PATH)
	return clean(file.get_value("personnel", "choices", PackedByteArray()))


static func save_profile(choices: PackedByteArray) -> Error:
	var file := ConfigFile.new()
	file.set_value("personnel", "choices", choices)
	return file.save(SAVE_PATH)
