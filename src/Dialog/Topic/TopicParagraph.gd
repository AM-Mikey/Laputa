extends Resource
class_name TopicParagraph
#One thing the book can say about a Topic. Learned with /t,<topic>,<id> (or "basic", which /t,<topic> always grants).

@export var id: String = "basic"
@export_multiline var text: String = ""
