"""Canonical object names shared by every development dataset."""
import re

DOG_BREEDS = {
    "affenpinscher", "afghan hound", "airedale", "airedale terrier", "akita", "american bulldog",
    "american pit bull terrier", "american staffordshire terrier", "australian shepherd", "basenji",
    "basset", "basset hound", "beagle", "bedlington terrier", "bernese mountain dog", "bichon frise",
    "black and tan coonhound", "blenheim spaniel", "bloodhound", "bluetick", "border collie",
    "border terrier", "borzoi", "boston bull", "boston terrier", "bouvier des flandres", "boxer dog",
    "brabancon griffon", "briard", "brittany spaniel", "bull mastiff", "bull terrier", "bulldog",
    "bullmastiff", "cairn", "cairn terrier", "cavalier king charles spaniel", "chesapeake bay retriever",
    "chihuahua", "chow", "chow chow", "clumber", "clumber spaniel", "cockapoo", "cocker spaniel",
    "collie", "curly coated retriever", "dachshund", "dalmatian", "dandie dinmont", "doberman",
    "doberman pinscher", "english cocker spaniel", "english foxhound", "english setter",
    "english springer", "english springer spaniel", "entlebucher", "eskimo dog", "flat coated retriever",
    "french bulldog", "german shepherd", "german short haired pointer", "giant schnauzer",
    "golden retriever", "gordon setter", "great dane", "great pyrenees", "greater swiss mountain dog",
    "greyhound", "groenendael", "havanese", "ibizan hound", "irish setter", "irish terrier",
    "irish water spaniel", "irish wolfhound", "italian greyhound", "jack russell terrier",
    "japanese chin", "japanese spaniel", "keeshond", "kelpie", "kerry blue terrier", "komondor",
    "kuvasz", "labradoodle", "labrador", "labrador retriever", "lakeland terrier", "leonberg",
    "leonberger", "lhasa", "lhasa apso", "malamute", "malinois", "maltese", "maltese dog",
    "mastiff", "mexican hairless", "miniature pinscher", "miniature poodle", "miniature schnauzer",
    "newfoundland", "norfolk terrier", "norwegian elkhound", "norwich terrier", "old english sheepdog",
    "otterhound", "papillon", "pekinese", "pekingese", "pembroke", "pembroke welsh corgi",
    "pomeranian", "poodle", "pudel", "pug", "redbone", "rhodesian ridgeback", "rottweiler",
    "saint bernard", "saluki", "samoyed", "schipperke", "scotch terrier", "scottish deerhound",
    "scottish terrier", "sealyham terrier", "shar pei", "shetland sheepdog", "shiba inu", "shih tzu",
    "siberian husky", "silky terrier", "soft coated wheaten terrier", "spaniel",
    "staffordshire bullterrier", "standard poodle", "standard schnauzer", "sussex spaniel",
    "tibetan mastiff", "tibetan terrier", "toy poodle", "toy terrier", "vizsla",
    "walker hound", "weimaraner", "welsh springer spaniel", "west highland white terrier",
    "wheaten terrier", "whippet", "wire haired fox terrier", "yorkshire terrier",
}
CAT_BREEDS = {
    "abyssinian", "bengal", "birman", "bombay", "british shorthair", "egyptian mau", "himalayan",
    "maine coon", "persian", "ragdoll", "russian blue", "siamese", "sphynx",
}
ALIASES = {
    # LVIS qualifiers distinguish senses; remove them only with an explicit,
    # reviewed replacement. In particular, storage tanks are not military tanks,
    # computer mice are not animals, and plastic/paper bags remain distinct.
    "bat (animal)": "bat", "batter (food)": "batter", "beef (food)": "beef",
    "bus (vehicle)": "bus", "cab (taxi)": "taxi", "cap (headwear)": "cap",
    "car (automobile)": "car", "automobile": "car", "auto (automobile)": "car",
    "chicken (animal)": "chicken", "chili (vegetable)": "chili pepper",
    "crisp (potato chip)": "potato chip", "cocoa (beverage)": "hot chocolate",
    "cork (bottle plug)": "cork", "crab (animal)": "crab", "date (fruit)": "date",
    "drum (musical instrument)": "drum", "fig (fruit)": "fig",
    "flip flop (sandal)": "flip flop", "football (american)": "american football",
    "glass (drink container)": "drinking glass", "gondola (boat)": "gondola",
    "iron (for clothing)": "iron", "lamb (animal)": "sheep", "lamb": "sheep",
    "legging (clothing)": "leggings", "speaker (stero equipment)": "speaker",
    "mailbox (at home)": "mailbox", "mat (gym equipment)": "gym mat",
    "mixer (kitchen tool)": "stand mixer", "mouse (computer equipment)": "computer mouse",
    "monitor (computer equipment) computer monitor": "computer monitor",
    "octopus (animal)": "octopus", "octopus (food)": "octopus",
    "salmon (food)": "salmon", "sandal (type of shoe)": "sandal",
    "scale (measuring instrument)": "weighing scale", "shaver (electric)": "electric razor",
    "shredder (for paper)": "paper shredder", "slipper (footwear)": "slipper",
    "sparkler (fireworks)": "sparkler", "squid (food)": "squid",
    "stapler (stapling machine)": "stapler", "statue (sculpture)": "statue",
    "steak (food)": "steak", "stereo (sound system)": "stereo",
    "straw (for drinking)": "drinking straw", "sugarcane (plant)": "sugarcane",
    "suit (clothing)": "suit", "tank (storage vessel)": "storage tank",
    "tank top (clothing)": "tank top", "tape (sticky cloth or paper)": "tape",
    "tights (clothing)": "tights", "toast (food)": "toast",
    "tractor (farm equipment)": "tractor", "train (railroad vehicle)": "train",
    "truffle (chocolate)": "chocolate truffle", "turkey (food)": "turkey",
    "turtleneck (clothing)": "turtleneck", "puffer (fish)": "pufferfish",
    "ax": "axe", "baguet": "baguette", "bandanna": "bandana", "barrow": "wheelbarrow",
    "bass horn": "tuba", "beeper": "pager", "bridal gown": "wedding dress",
    "bullhorn": "megaphone", "coat hanger": "clothes hanger", "cock": "rooster",
    "edible corn": "corn", "cornet": "trumpet", "crape": "crepe",
    "crescent roll": "croissant", "police cruiser": "police car", "die": "dice",
    "tux": "tuxedo", "domestic ass": "donkey", "dress hat": "top hat",
    "fire engine": "fire truck", "fireplug": "fire hydrant", "giant panda": "panda",
    "gull": "seagull", "hog": "pig", "kennel": "doghouse", "motor scooter": "scooter",
    "pencil box": "pencil case", "pepper mill": "pepper grinder", "power shovel": "excavator",
    "prawn": "shrimp", "radio receiver": "radio", "solar array": "solar panel",
    "streetlight": "street lamp", "telephone booth": "phone booth",
    "toilet tissue": "toilet paper", "automatic washer": "washing machine",
    "water faucet": "water tap", "water scooter": "jet ski",
    "usb flash drive": "usb drive", "table tennis paddle": "ping pong paddle",
    "cassette tape": "cassette", "tennis racquet": "tennis racket",
    "cd": "compact disc", "game controller": "gamepad", "video game controller": "gamepad",
    "pug dog": "dog", "shepherd dog": "dog", "puppy": "dog", "puppies": "dog",
    "kitten": "cat", "kittens": "cat", "tabby cat": "cat", "tabby": "cat",
    "domestic dog": "dog", "domestic cat": "cat", "dog animal": "dog", "cat animal": "cat",
    "aeroplane": "airplane", "motorbike": "motorcycle", "motorcar": "car",
    "cell phone": "smartphone", "cellular telephone": "smartphone", "mobile phone": "smartphone",
    "couch": "couch", "sofa": "couch", "refrigerator": "fridge", "television set": "television",
    "tv": "television", "moustache": "mustache", "doughnut": "donut", "teddy bear": "teddy bear",
    "aubergine": "eggplant", "courgette": "zucchini", "maize": "corn", "human being": "person",
    "person human": "person", "spectacles": "glasses", "eyeglasses": "glasses",
    "wristwatch": "watch", "envelope": "letter", "penis": "dick", "buttocks": "ass",
}


def normalize(name):
    name = name.lower().replace("_", " ").replace("-", " ")
    name = re.sub(r"\s+", " ", name).strip()
    return name


def canonical(name, *, dataset=None):
    label = normalize(name)
    if dataset == "stanford-dogs":
        return "dog"
    if label in DOG_BREEDS:
        return "dog"
    if label in CAT_BREEDS:
        return "cat"
    # Boxer and Maltese have non-animal meanings outside breed datasets.
    if dataset == "oxford-pets":
        if label in {"boxer", "maltese", "saint bernard", "american pit bull terrier"}:
            return "dog"
        if label.startswith("english cocker spaniel"):
            return "dog"
    return ALIASES.get(label, label)


def check_breeds():
    for breed in DOG_BREEDS:
        if canonical(breed) != "dog":
            raise AssertionError(breed)
    for distinct in ("fox", "wolf", "sheep", "cow", "cat"):
        if canonical(distinct) != distinct:
            raise AssertionError(f"Incorrect animal merge: {distinct}")


if __name__ == "__main__":
    check_breeds()
    print(f"Verified {len(DOG_BREEDS)} dog breed aliases -> dog, with distinct fox/wolf/sheep categories")
