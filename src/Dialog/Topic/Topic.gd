@icon("res://assets/Icon/TopicIcon.png")
extends Resource
class_name Topic

@export var topic_name: String = "Null Topic"
#/t,<id> always grants "basic"; /t,<id>,<paragraph> grants that paragraph too. Paragraphs can be learned in any order.
@export var paragraphs: Array[TopicParagraph] = []


func get_id() -> String:
	return resource_path.get_file().get_basename().to_snake_case()


static func get_path_for_id(topic_id: String) -> String:
	return "res://src/Dialog/Topic/%s.tres" % topic_id.to_pascal_case() #file names are PascalCase; exported builds are case sensitive


static func load_by_id(topic_id: String) -> Topic:
	var path = get_path_for_id(topic_id)
	if !ResourceLoader.exists(path):
		printerr("ERROR: no topic with id %s (looked for %s)" % [topic_id, path])
		return null
	return load(path)


func has_paragraph(paragraph_id: String) -> bool:
	for p in paragraphs:
		if p.id == paragraph_id:
			return true
	return false
