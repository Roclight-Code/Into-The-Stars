class_name CorruptEffect
extends RichTextEffect
## Makes some letters jitter, flash brighter or blink out, like a corrupted signal.
## Use it in a RichTextLabel as [corrupt]text[/corrupt]. Optional settings:
##   [corrupt amount=4 rate=14 odds=0.35]text[/corrupt]
##   amount = how far letters jump (pixels), rate = how often they re-roll (per second),
##   odds   = share of letters misbehaving at any moment (0 to 1).

var bbcode := "corrupt"


func _process_custom_fx(c: CharFXTransform) -> bool:
	var amount: float = c.env.get("amount", 3.0)
	var rate: float = c.env.get("rate", 14.0)
	var odds: float = c.env.get("odds", 0.35)

	var slot := floorf(c.elapsed_time * rate)
	if _rand(c.range.x, slot) > odds:
		return true   # this letter behaves for now

	var rx := _rand(c.range.x + 1000, slot)
	var ry := _rand(c.range.x + 2000, slot)
	c.offset += Vector2(rx - 0.5, ry - 0.5) * 2.0 * amount
	if ry > 0.85:
		c.color = c.color.lerp(Color.WHITE, 0.8)
	if rx < 0.04:
		c.visible = false
	return true


func _rand(index: int, slot: float) -> float:
	return fposmod(sin(float(index) * 12.9898 + slot * 78.233) * 43758.5453, 1.0)
