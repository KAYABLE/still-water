class_name MerchantOffer
extends Resource

# One line in a merchant's stock: the item and its price in pearls.
# Kept as a resource so a scene can list offers the same way it
# lists any other item data (ItemData / EquipmentData / SpellData).

@export var item: Resource
@export var price: int = 100
