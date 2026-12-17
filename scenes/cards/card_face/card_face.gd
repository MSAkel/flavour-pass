class_name CardFace
extends Control

## Printed side of a card: full card art per type, name banner, icon, type label, and rules text.
## Authored at a fixed size. Hosts call fit_to() so the whole face scales as one piece
## and the art never distorts.
## Presentation only. Input, hover, and shop behavior live in CardUI.

# Name text carries rarity for technique, since the banner fill shows the card type. Spot cards have none.
const RARITY_NAME_COLORS := {
	Card.Rarity.COMMON: Color(1, 1, 1, 1),
	Card.Rarity.UNCOMMON: Color(0.62, 0.84, 1, 1),
	Card.Rarity.RARE: Color(0.86, 0.72, 1, 1),
}
# Warm highlight so the selected card reads clearly above its neighbors.
const SELECTED_TINT := Color(1.15, 1.1, 0.75, 1.0)
# Text starts at the size authored in the scene (scaled by Text size) and shrinks toward these until
# it fits. The face can't grow, so the floor stays at the 14 minimum at every Text size; the card's
# tooltip shows the full text at the scaled size.
const NAME_MIN_FONT_SIZE := UiText.MIN_SIZE
const NAME_MAX_WIDTH := 178.0
const SUB_LABEL_MIN_FONT_SIZE := UiText.MIN_SIZE
const BANNER_TEXT_MARGIN := 16.0
const DESCRIPTION_MIN_FONT_SIZE := UiText.MIN_SIZE
# Meal requirement row above the rules text. Kind slots ("any Vegetable") sit on a round
# backdrop so they read apart from named cards, which show their own icon bare.
const REQUIREMENT_ICON_SIZE := 18.0
const REQUIREMENT_ICON_PADDING := 1.0
# The name banner sits this much darker than the card art, matching the banner printed on it.
const BANNER_DARKEN := 0.12

# Full card art, rules-text keyword colour, and printed banner width per card type. Set in card_face.tscn.
@export var ingredient_art: Texture2D
@export var kitchenware_art: Texture2D
@export var meal_art: Texture2D
@export var technique_art: Texture2D
@export var ingredient_keyword_color: Color
@export var kitchenware_keyword_color: Color
@export var meal_keyword_color: Color
@export var technique_keyword_color: Color
@export var ingredient_banner_width: float
@export var kitchenware_banner_width: float
@export var meal_banner_width: float
@export var technique_banner_width: float

@onready var _background: TextureRect = %Background
@onready var _name_banner: PanelContainer = %NameBanner
@onready var _banner_label: Label = %BannerLabel
@onready var _name_label: Label = %NameLabel
@onready var _icon: CardIcon = %Icon
@onready var _sub_label: Label = %SubLabel
@onready var _description: RichTextLabel = %Description
@onready var _requirement_icons: HBoxContainer = %RequirementIcons
@onready var _selection_glow: Panel = %SelectionGlow
@onready var _sold_overlay: Panel = %SoldOverlay

# Largest text sizes at 100%, read from the scene so the look is tuned in one place.
@onready var _name_font_size := UiText.base_size(_name_label, &"font_size")
@onready var _banner_font_size := UiText.base_size(_banner_label, &"font_size")
@onready var _sub_label_font_size := UiText.base_size(_sub_label, &"font_size")
@onready var _description_font_size := UiText.base_size(_description, &"normal_font_size")

# Name colour authored in the scene, restored for cards without a rarity tint.
@onready var _name_color: Color = _name_label.get_theme_color("font_color")

var _keyword_color := CardKeywordGlossary.COLOR
var _card: Card = null


func _ready() -> void:
	EventBus.text_scale_changed.connect(_on_text_scale_changed)


func _on_text_scale_changed(_scale: float) -> void:
	if _card != null:
		_apply_name(_card)
		_apply_banner_and_sub(_card)
		_apply_description(_card)


## Binds every printed field from the shared Card resource.
func set_card(card: Card) -> void:
	if not is_node_ready():
		await ready
	_card = card
	_apply_design(card)
	_icon.setup(card)
	_apply_name(card)
	_apply_banner_and_sub(card)
	_apply_requirement_icons(card)
	_apply_description(card)


## Scales the face uniformly to fit rect, top-aligned and centered.
## The rect is in the parent's local space.
func fit_to(rect: Rect2) -> void:
	var face_scale := minf(rect.size.x / size.x, rect.size.y / size.y)
	scale = Vector2.ONE * face_scale
	position = rect.position + Vector2((rect.size.x - size.x * face_scale) * 0.5, 0.0)


func set_selected(selected: bool) -> void:
	_selection_glow.visible = selected
	_background.modulate = SELECTED_TINT if selected else Color.WHITE


func set_sold(sold: bool) -> void:
	_sold_overlay.visible = sold


## The card name sits under the icon. Techniques tint it by rarity.
func _apply_name(card: Card) -> void:
	_name_label.text = card.name
	_name_label.add_theme_font_size_override("font_size", _fitted_font_size(
		_name_label.get_theme_font("font"),
		card.name,
		NAME_MAX_WIDTH,
		maxi(UiText.size(_name_font_size), NAME_MIN_FONT_SIZE),
		NAME_MIN_FONT_SIZE
	))
	if card is TileCard:
		_name_label.add_theme_color_override("font_color", _name_color)
	else:
		_name_label.add_theme_color_override("font_color", RARITY_NAME_COLORS.get(card.rarity, Color.WHITE))


## The banner shows the card type; small text under the name shows an Ingredient's kind, or a Meal's family and course.
func _apply_banner_and_sub(card: Card) -> void:
	var type_text := card.get_card_kind_label()
	if card is TileCard:
		type_text = GameTerms.get_tile_card_type_label(card as TileCard)
	_banner_label.text = type_text
	_banner_label.add_theme_font_size_override("font_size", _fitted_font_size(
		_banner_label.get_theme_font("font"),
		type_text,
		_name_banner.custom_minimum_size.x - BANNER_TEXT_MARGIN,
		maxi(UiText.size(_banner_font_size), NAME_MIN_FONT_SIZE),
		NAME_MIN_FONT_SIZE
	))
	var sub_text := ""
	if card is TileCard and (card as TileCard).type == TileCard.TileCardType.INGREDIENT:
		sub_text = (card as TileCard).get_distinct_recipe_tag_label()
	elif card is MealCard:
		var meal := card as MealCard
		var parts: Array[String] = []
		for part: String in [MealRules.family_label(meal.family), MealRules.course_label(meal.course)]:
			if not part.is_empty():
				parts.append(part)
		sub_text = " · ".join(parts)
	_sub_label.text = sub_text
	_sub_label.visible = not sub_text.is_empty()
	_sub_label.add_theme_font_size_override("font_size", _fitted_font_size(
		_sub_label.get_theme_font("font"),
		sub_text,
		size.x - _sub_label.offset_left + _sub_label.offset_right,
		maxi(UiText.size(_sub_label_font_size), SUB_LABEL_MIN_FONT_SIZE),
		SUB_LABEL_MIN_FONT_SIZE
	))


func _apply_description(card: Card) -> void:
	# Keywords such as Flavour, Mult, and Rating are colored in CardKeywordGlossary.
	_description.text = CardKeywordGlossary.to_bbcode(card.get_description_text(), _keyword_color)
	_description.add_theme_font_size_override(
		"normal_font_size",
		_fitted_description_font_size(CardKeywordGlossary.to_plain(card.get_description_text()))
	)


## Small icons for each card a Meal needs on its station. Hidden for every other card.
func _apply_requirement_icons(card: Card) -> void:
	for child: Node in _requirement_icons.get_children():
		child.queue_free()
	var entries: Array[Dictionary] = []
	if card is MealCard:
		entries = (card as MealCard).get_requirement_icons()
	_requirement_icons.visible = not entries.is_empty()
	for entry: Dictionary in entries:
		_requirement_icons.add_child(_make_requirement_icon(entry["icon"], entry["kind"]))


func _make_requirement_icon(texture: Texture2D, kind: StringName) -> PanelContainer:
	var slot := PanelContainer.new()
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var backdrop := StyleBoxFlat.new()
	backdrop.set_content_margin_all(REQUIREMENT_ICON_PADDING)
	if kind.is_empty():
		backdrop.draw_center = false
	else:
		backdrop.bg_color = CardTypeColors.KITCHENWARE if kind == TileCard.TAG_KITCHENWARE else CardTypeColors.INGREDIENT
		backdrop.set_corner_radius_all(int(REQUIREMENT_ICON_SIZE))
	slot.add_theme_stylebox_override("panel", backdrop)
	var icon := TextureRect.new()
	icon.texture = texture
	icon.custom_minimum_size = Vector2.ONE * REQUIREMENT_ICON_SIZE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(icon)
	return slot


## Picks the card art and keyword colour for the card's type, and matches the name banner to it.
func _apply_design(card: Card) -> void:
	var accent := CardTypeColors.for_card(card)
	if accent == CardTypeColors.MEAL:
		_background.texture = meal_art
		_keyword_color = meal_keyword_color
		_name_banner.custom_minimum_size.x = meal_banner_width
	elif accent == CardTypeColors.TECHNIQUE:
		_background.texture = technique_art
		_keyword_color = technique_keyword_color
		_name_banner.custom_minimum_size.x = technique_banner_width
	elif accent == CardTypeColors.KITCHENWARE:
		_background.texture = kitchenware_art
		_keyword_color = kitchenware_keyword_color
		_name_banner.custom_minimum_size.x = kitchenware_banner_width
	else:
		_background.texture = ingredient_art
		_keyword_color = ingredient_keyword_color
		_name_banner.custom_minimum_size.x = ingredient_banner_width
	# Self modulate tints the banner and leaves the name text alone.
	_name_banner.self_modulate = accent.darkened(BANNER_DARKEN)


## Largest font size that keeps the text on one line within max_width.
## Stops at min_size, even when that still overflows.
func _fitted_font_size(
	font: Font,
	text: String,
	max_width: float,
	max_size: int,
	min_size: int
) -> int:
	var font_size := max_size
	while font_size > min_size and _text_width(font, text, font_size) > max_width:
		font_size -= 1
	return font_size


func _text_width(font: Font, text: String, font_size: int) -> float:
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x


## Largest font size whose wrapped lines fit the description box.
func _fitted_description_font_size(plain_text: String) -> int:
	var font := _description.get_theme_font("normal_font")
	var box := _description.size
	var font_size := maxi(UiText.size(_description_font_size), DESCRIPTION_MIN_FONT_SIZE)
	while font_size > DESCRIPTION_MIN_FONT_SIZE:
		var text_size := font.get_multiline_string_size(
			plain_text,
			HORIZONTAL_ALIGNMENT_CENTER,
			box.x,
			font_size
		)
		if text_size.y <= box.y:
			break
		font_size -= 1
	return font_size
