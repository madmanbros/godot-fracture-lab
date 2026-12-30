@tool
extends RefCounted

enum Mode { STATIC, COSMETIC, CHIP, MIXED, FULL, HEAVY }
const MODES=["Static","Cosmetic damage only","Chipping only","Chipping + full destruction","Fully destructible","Heavy impact only"]
const MATERIALS=["Ceramic","Glass","Soft wood","Hard wood","Stone","Concrete","Metal"]
const PIECES=[24,32,28,44,72,60,36]
const PARTICLES=[16,20,12,16,24,24,12]
const BREAK=[24,12,42,72,95,108,180]
const MINIMUM=[5,3,7,10,14,16,24]
const DENSITY=[850,900,340,650,1150,1250,1800]
const TINT=[Color("d79d74"),Color("bbecff"),Color("cca270"),Color("94613e"),Color("aba399"),Color("93928b"),Color("ffb446")]
const HELP=["Solid, no damage or effects.","Impact particles only. No physical debris.","Local chips only. The core stays solid.","Light hits chip. Strong hits release chunks.","Breaks above threshold. Glass and ceramic shatter.","Strong blasts and vehicle hits only. Bullets cannot break it."]

static func dropdown(items:Array, parent:Control, index:int)->OptionButton:
	var option:=OptionButton.new()
	for item in items: option.add_item(item)
	option.select(index)
	parent.add_child(option)
	return option

static func apply_to(obj, mode:int, mat:int):
	obj.reaction=mode
	obj.substance=mat
	obj.chipping=mode in [Mode.CHIP,Mode.MIXED]
	obj.break_impulse=BREAK[mat]
	obj.chip_impulse=MINIMUM[mat]
	obj.effect_limit=PARTICLES[mat]
	obj.allow_secondary=mode>=Mode.MIXED and obj.allow_secondary
