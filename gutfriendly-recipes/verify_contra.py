# -*- coding: utf-8 -*-
import json, re
R = json.load(open("gutfriendly-recipes/output/recipes_zh.json", encoding="utf-8"))["recipes"]

RULES = {
 "is_dairy_free": r"(cream cheese|cheddar|mozzarella|parmesan|gruyere|feta|ricotta|heavy cream|sour cream|double cream|yogurt|yoghurt|\bmilk\b)",
 "is_meat_free": r"(chicken breast|chicken thigh|chicken leg|beef|veal|pork|lamb|turkey|duck|bacon|ham\b|sausage|mince|ground meat)",
 "is_fish_free": r"(salmon|tuna|cod\b|haddock|mackerel|sardine|anchov|sea bass|tilapia|trout|halibut|\bfish fillet|fish sauce)",
 "is_shellfish_free": r"(prawn|shrimp|crab|lobster|crayfish|mussel|scallop|squid|octopus|calamari)",
 "is_egg_free": r"(\begg\b|\beggs\b|egg white|egg yolk)",
 "is_peanut_free": r"(\bpeanut\b)",
 "is_tree_nut_free": r"(almond|cashew|walnut|pecan|pistachio|hazelnut|macadamia|pine nut)",
 "is_soy_free": r"(soy sauce|soybean|tofu|soy milk|tamari|miso)",
 "is_gluten_free": r"(wheat flour|all-purpose flour|plain flour|self-raising flour|breadcrumb|semolina|barley|\bpasta\b|\bbread\b)",
}
EXCL = {
 "is_dairy_free": r"(coconut milk|almond milk|soy milk|oat milk|rice milk|peanut butter|cocoa butter|coconut butter|almond butter|cashew butter|coconut yogurt)",
}
for tag, pat in RULES.items():
    hits = []
    for r in R:
        if tag not in r["label_ids"]:
            continue
        blob = " ".join((i["text"] or "") for i in r["ingredients"])
        if tag in EXCL:
            for ex in re.findall(EXCL[tag], blob, re.I):
                blob = re.sub(re.escape(ex), " ", blob, flags=re.I)
        m = re.findall(pat, blob, re.I)
        if m:
            hits.append((r["name_zh"], r["id"], sorted({x.lower() for x in m})[:3]))
    print(f"{tag:<20} 命中 {len(hits):>3} 道")
    for h in hits[:4]:
        print("      ", h[0], "|", h[1], "|", h[2])
