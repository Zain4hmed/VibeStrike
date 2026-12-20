extends Resource

const REGION := Rect2i(-75,-184,231,369)
const INVALID := -32768
@export var heights: PackedByteArray

func height_at(cell: Vector2i) -> float:
    if not REGION.has_point(cell) or heights.size() != REGION.size.x * REGION.size.y * 2:
        return INF
    var index := ((cell.y-REGION.position.y)*REGION.size.x+cell.x-REGION.position.x)*2
    var value := heights.decode_s16(index)
    return INF if value == INVALID else value / 100.0
