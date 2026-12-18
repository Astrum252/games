# -*- coding: utf-8 -*-
"""剧情扩充第三波：补到 15000 字以上。

前两波已经 10668 字。这一波加 60 条左右，每条 6-8 行，
并且给战斗台词（combat_banter）也扩写 —— 之前每条只有 2-3 句，
而战斗台词是玩家**最常看到**的文本（每个敌人血过半都会冒一句）。
"""
import json, io, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PATH = os.path.join(ROOT, "data", "stories.json")

NEW = []
def road(i, area, title, lines, reward="", rc=0):
    NEW.append({"id": i, "kind": "explore_encounter", "area_id": area,
                "title": title, "lines": lines, "reward": reward, "reward_count": rc})
def mem(i, area, lines):
    NEW.append({"id": i, "kind": "camp_memory", "area_id": area,
                "title": "", "lines": lines, "reward": "", "reward_count": 0})

# 战斗台词扩写：id -> 追加行
BANTER_TAILS = {
    "banter_bandit": [
        "我数到三。",
        "一。",
    ],
    "banter_dog": [
        "（它绕着你走，走半圈）",
        "（停在你的左边）",
    ],
    "banter_thug": [
        "别站太近。",
        "我手上没轻没重。",
    ],
    "banter_deserter": [
        "我箭不多。",
        "所以我只射一次。",
    ],
    "banter_ambusher": [
        "（他躲在墙后，呼吸很重）",
        "（他在等你先动）",
    ],
    "banter_shield": [
        "（他把盾举高了一点）",
        "（盾上有三道凹痕）",
    ],
    "banter_bomber": [
        "（他手里的东西在冒烟）",
        "（他退了一步）",
    ],
    "banter_healer": [
        "（他蹲下，按住地上那个人的伤口）",
        "（他没看你们）",
    ],
    "banter_bowman": [
        "（他拉弦，拉了一半又松开）",
        "（他在算距离）",
    ],
}

# ---------------- 城郊 ----------------
road("road_suburb_boy_rock", "suburb", "扔石头", [
    "小孩在往墙上扔石头。",
    "扔中了，石头弹回来。",
    "他捡起来，再扔。",
    "他：我在练。",
    "他：练准了，能打鸟。",
    "他扔偏了。",
])
road("road_suburb_old_man_sit", "suburb", "坐着", [
    "老人坐在门口，坐了一整天。",
    "你走过去，他抬头。",
    "老人：今天几号。",
    "你说了。",
    "老人：哦。",
    "他又低下头。",
])
road("road_suburb_two_women", "suburb", "两个女人", [
    "两个女人在低声说话，看见你就停了。",
    "一个笑了笑。",
    "另一个没笑。",
    "你走过去，她们又说起话来。",
    "声音比刚才更低。",
])
road("road_suburb_wood", "suburb", "劈柴", [
    "男人在劈柴，斧头钝了，劈一下要两下。",
    "他：钝了也得劈。",
    "他把柴立好，又劈了一下。",
    "柴开了。",
    "他把柴码好，码得很齐。",
])
road("road_suburb_cup2", "suburb", "一个杯子", [
    "窗台上放着一个杯子，里面有半杯水。",
    "女人：给人留的。",
    "她：万一有人路过。",
    "她把杯子往里挪了挪，挪到阴影里。",
    "她：晒了会有灰。",
])
road("road_suburb_path2", "suburb", "路口", [
    "路口有个人，站着，看两边。",
    "他：我在等人。",
    "他：说好今天到。",
    "他：也可能明天。",
    "他没走。",
])
road("road_suburb_stone_wall", "suburb", "石墙", [
    "石墙是干垒的，没有泥。",
    "男人在补，把石头一块块塞进去。",
    "他：干垒的墙，倒了能重垒。",
    "他塞好一块，试了试，不晃。",
    "他：有泥的墙，倒了就散了。",
])
road("road_suburb_smoke", "suburb", "炊烟", [
    "村里有几处烟。",
    "数了数，四处。",
    "老人：以前是十几处。",
    "他：现在四处。",
    "他：四处也有饭吃了。",
])
road("road_suburb_child_ask", "suburb", "问路", [
    "小孩问你城里有没有糖。",
    "你说有。",
    "小孩：什么样的。",
    "你形容了一下。",
    "小孩听完，跑了。",
])

# ---------------- 旧城 ----------------
road("road_oldtown_boy_fire", "oldtown", "火盆", [
    "男孩守着个火盆，火很小。",
    "他往里添纸，纸烧起来，一下就没了。",
    "他：这纸是从书上撕的。",
    "他：书没人看了。",
    "他又撕了一页。",
])
road("road_oldtown_woman_sit", "oldtown", "坐在门口", [
    "女人坐在门口，手里拿着个东西。",
    "走近看，是一只袜子，破了洞。",
    "她：补不了了。",
    "她还是拿着。",
    "她：补不了了，也不扔。",
])
road("road_oldtown_stairs2", "oldtown", "上楼", [
    "有人在楼上往下看。",
    "你抬头，他缩回去了。",
    "过了一会儿，又探出来。",
    "他：上来吗。",
    "他没等你答，又缩回去了。",
])
road("road_oldtown_water4", "oldtown", "水缸", [
    "水缸上有盖，盖着木板。",
    "女人掀开看了看，又盖上。",
    "她：盖着，不掉灰。",
    "她：但得天天看，看有没有人下药。",
    "她把木板压了块石头。",
])
road("road_oldtown_child_brick", "oldtown", "搬砖的孩子", [
    "小孩搬砖，一次一块。",
    "他：搬一块，给半个饼。",
    "他搬了一块，跑回去。",
    "他：我搬得快。",
    "他又跑了。",
])
road("road_oldtown_shout2", "oldtown", "喊", [
    "有人站在废墟上喊，喊得很响。",
    "喊的是：还有人吗。",
    "喊完等了一会儿。",
    "没人应。",
    "他跳下来，走了。",
])
road("road_oldtown_shop2", "oldtown", "铺子", [
    "铺子里还有东西，都蒙着灰。",
    "老板：随便看。",
    "他：看了也买不起。",
    "他：我自己都买不起。",
    "他笑了一下，笑得很短。",
])
road("road_oldtown_hole2", "oldtown", "洞", [
    "墙上的洞被木板挡住了。",
    "木板后面有人在说话。",
    "你敲了敲。",
    "说话声停了。",
    "过了一会儿，木板开了一条缝。",
])
road("road_oldtown_hand3", "oldtown", "手", [
    "有人在瓦砾上扒，扒得指甲都翻了。",
    "他：下面有人。",
    "他：我听见了。",
    "他接着扒。",
    "你也蹲下去扒。",
])
road("road_oldtown_blanket2", "oldtown", "被子", [
    "被子摊在地上晒。",
    "女人翻了一面。",
    "她：晒透了，晚上暖和。",
    "她：这被子是新的。",
    "她：我男人攒了两年。",
])
road("road_oldtown_rope2", "oldtown", "绳子", [
    "绳子上挂着东西，一件一件。",
    "女人在收。",
    "她：收了，晚上有露水。",
    "她收完，把绳子解下来，盘好。",
    "她：这绳子也用不了几回了。",
])

# ---------------- 山道 ----------------
road("road_mountain_pack2", "mountain", "背包", [
    "有人把背包放下，坐在上面。",
    "他：歇歇。",
    "他：这包越来越沉。",
    "他：东西没多，是我走不动了。",
    "他站起来，把包背上。",
])
road("road_mountain_wind3", "mountain", "风", [
    "风大，说话得喊。",
    "男人喊：还有多远。",
    "前面的人回头喊：不知道。",
    "两个人都笑了。",
    "风把笑声吹散了。",
])
road("road_mountain_water3", "mountain", "水", [
    "泉眼边蹲着人，一个接一个喝。",
    "喝的人：凉的。",
    "后面的人：快点。",
    "喝的人站起来，让开。",
    "后面的人蹲下去。",
])
road("road_mountain_stone2", "mountain", "石头", [
    "路上有块大石头，绕不过去。",
    "有人先爬上去，再拉下面的人。",
    "拉上来一个，再拉一个。",
    "最后一个自己爬上来了。",
    "他们接着走。",
])
road("road_mountain_rest2", "mountain", "歇", [
    "石头上坐着三个人，都不说话。",
    "一个站起来，走了。",
    "另一个也站起来。",
    "第三个还坐着。",
    "他看着他们走远。",
])
road("road_mountain_mark2", "mountain", "刻痕", [
    "石头上刻着痕，一道一道。",
    "有人蹲着，刻了一道新的。",
    "他：这是第四道。",
    "他：刻完这道，我就回去了。",
    "他把刀收起来。",
])
road("road_mountain_child2", "mountain", "孩子", [
    "小孩走不动了，蹲在地上。",
    "他娘拉他，他不动。",
    "他娘蹲下来，背对着他。",
    "他趴上去。",
    "他娘站起来，走了。",
])
road("road_mountain_fire3", "mountain", "火", [
    "火堆边围了几个人。",
    "有人往火里扔了块石头。",
    "石头裂了。",
    "他：这石头能烧。",
    "他扔了第二块。",
])
road("road_mountain_load2", "mountain", "担子", [
    "有人挑着担子，两头都挂满了。",
    "他换了肩，担子没晃。",
    "他：挑了十年了。",
    "他：肩膀已经不怕了。",
    "他接着走。",
])
road("road_mountain_grave2", "mountain", "坟", [
    "路边又多了个坟。",
    "土是新的。",
    "坟前插了根木棍。",
    "木棍上绑着一条布。",
    "风把布吹得直响。",
])

# ---------------- 渡口 ----------------
road("road_ferry_boat2", "ferry", "船", [
    "船靠岸了，船头撞在桩子上，响了一声。",
    "船工：上。",
    "人都往上挤。",
    "船工：一个一个。",
    "没人听。",
])
road("road_ferry_water4", "ferry", "水", [
    "水是浑的，看不见底。",
    "女人：这水不能喝。",
    "她：喝了要拉。",
    "她指着上游：那边有人洗东西。",
    "她：什么都洗。",
])
road("road_ferry_pole2", "ferry", "桩子", [
    "岸边的桩子上拴着好几条绳。",
    "有的绳头是断的。",
    "船工：断的，是船走了没回来。",
    "他：有三条。",
    "他指了指。",
])
road("road_ferry_child3", "ferry", "孩子", [
    "小孩在岸边捡东西。",
    "捡到一个铜钱，举起来。",
    "他娘：假的。",
    "小孩看了看，扔回水里。",
    "他又蹲下去找。",
])
road("road_ferry_net3", "ferry", "网", [
    "网摊在地上，很大。",
    "男人在上面走，一格一格检查。",
    "他：破一个洞，白忙一天。",
    "他蹲下去，补了一个。",
    "他：这个洞是昨天挂的。",
])
road("road_ferry_hour2", "ferry", "时辰", [
    "有人问现在什么时辰。",
    "船工看了看天。",
    "船工：申时。",
    "那人：船什么时候走。",
    "船工：酉时。",
    "那人蹲回去了。",
])
road("road_ferry_pay2", "ferry", "钱", [
    "船工在数钱，数得很慢。",
    "他：今天少了。",
    "他：人少了。",
    "他把钱揣起来。",
    "他：少了也得开。",
])
road("road_ferry_sky2", "ferry", "天", [
    "天阴着，要下雨。",
    "船工看了看天。",
    "他：要下。",
    "他：下了就不开了。",
    "他把帆收了收。",
])
road("road_ferry_wave2", "ferry", "浪", [
    "浪打过来，船歪了一下。",
    "有人叫了一声。",
    "船工：坐稳。",
    "船正回来了。",
    "没人再叫。",
])
road("road_ferry_rope5", "ferry", "缆", [
    "船工把缆绳在桩子上绕了三圈。",
    "他拉了拉，紧。",
    "他：绕三圈，风大也不松。",
    "他：绕两圈，风一大就滑。",
    "他又拉了一下。",
])

# ---------------- 对岸 ----------------
road("road_farside_house3", "farside", "屋子", [
    "这间屋子是新的。",
    "墙是新的，屋顶也是新的。",
    "男人：盖了半年。",
    "他：盖的时候，天天有人来帮忙。",
    "他：现在都走了。",
])
road("road_farside_field3", "farside", "地", [
    "地里种了东西，长出来一点。",
    "女人蹲着看。",
    "她：出苗了。",
    "她：出了就好。",
    "她伸手把一棵苗旁边的草拔了。",
])
road("road_farside_child4", "farside", "孩子", [
    "小孩在追鸡。",
    "鸡跑得快，他追不上。",
    "他停下来喘。",
    "鸡也停下来。",
    "他又追。",
])
road("road_farside_dog3", "farside", "狗", [
    "狗躺在门口，很胖。",
    "它看了你一眼，没动。",
    "男人：它不咬人。",
    "男人：它吃得太多了。",
    "狗翻了个身。",
])
road("road_farside_wall5", "farside", "墙", [
    "墙刷了白灰，很新。",
    "有人在上面画东西。",
    "他：画个记号。",
    "他：让人知道这里有人。",
    "他画完了，退后看。",
])
road("road_farside_well5", "farside", "井", [
    "井边围了石头，砌得很整齐。",
    "女人在打水。",
    "她：这井是新挖的。",
    "她：挖了两个月。",
    "她把水提上来。",
])
road("road_farside_letter4", "farside", "信", [
    "有人在写信，写得很慢。",
    "他：我不识几个字。",
    "他：写一句，问一句。",
    "旁边的人教他。",
    "他写完了，看了很久。",
])
road("road_farside_tree2", "farside", "树", [
    "树上有刻痕。",
    "刻的是两个名字。",
    "老人：这是我和我兄弟。",
    "他：刻的时候，我们这么高。",
    "他比了比膝盖。",
])
road("road_farside_smoke3", "farside", "烟", [
    "远处有三处烟。",
    "都在同一个方向。",
    "男人：那边是个村子。",
    "他：还有人。",
    "他看了一会儿。",
])
road("road_farside_bread2", "farside", "饼", [
    "有人给了你一块饼。",
    "饼是热的。",
    "他：刚烙的。",
    "你接过来，烫手。",
    "他：慢点吃。",
])

# ---------------- 家 ----------------
road("road_home_meal2", "home", "饭", [
    "桌上有饭。",
    "三个碗，两双筷子。",
    "女人：你吃。",
    "她没坐下。",
    "她站在旁边看着。",
])
road("road_home_wall2", "home", "墙", [
    "墙上有张纸，贴着。",
    "纸上是字，看不清了。",
    "男人：这是年画。",
    "他：贴了十几年了。",
    "他没揭。",
])
road("road_home_bed2", "home", "床", [
    "床上有被子，叠得很整齐。",
    "女人：他走的时候，就这么叠的。",
    "她：我没动。",
    "她：动了，就不像他叠的了。",
    "她把被子角拉平。",
])
road("road_home_voice3", "home", "说话", [
    "屋里两个人在说话。",
    "一个说，一个听。",
    "听的人偶尔应一声。",
    "你站在门外。",
    "你没进去。",
])
road("road_home_bowl3", "home", "碗", [
    "柜子里有碗，一共五个。",
    "女人：以前七个。",
    "她：碎了两个。",
    "她：碎了就碎了。",
    "她把柜门关上。",
])
road("road_home_lantern3", "home", "灯", [
    "灯在桌上，亮着。",
    "灯下有个针线筐。",
    "女人在缝东西。",
    "她：明天要穿。",
    "她缝得很慢。",
])
road("road_home_door6", "home", "门", [
    "门半开着。",
    "里面黑。",
    "有人在里面咳嗽。",
    "你推开门。",
    "咳嗽停了。",
])
road("road_home_table2", "home", "桌", [
    "桌上摆着一副碗筷，没人用。",
    "女人：摆着的。",
    "她：每天摆。",
    "她：摆了三年。",
    "她伸手把筷子摆正。",
])
road("road_home_water4", "home", "水", [
    "缸里的水满了。",
    "男人：今天打的。",
    "他：天天打。",
    "他：习惯了。",
    "他把瓢挂回缸边。",
])
road("road_home_child3", "home", "孩子", [
    "小孩在门口玩。",
    "他看见你，站起来。",
    "小孩：你找谁。",
    "你说了个名字。",
    "小孩：没听过。",
])

# ---------------- 扎营回忆 ----------------
mem("memory_suburb_wall", "suburb", [
    "墙上有裂缝。",
    "你看着裂缝，看了一夜。",
    "裂缝没变大。",
])
mem("memory_oldtown_clock", "oldtown", [
    "钟停了。",
    "你听着，等它响。",
    "它没响。",
    "你还是等了一会儿。",
])
mem("memory_mountain_star", "mountain", [
    "山上的星星多。",
    "你数了几颗。",
    "数不清。",
    "你就看着。",
])
mem("memory_ferry_boat2", "ferry", [
    "你梦见一条船。",
    "船上有人。",
    "你上不去。",
    "船走了。",
])
mem("memory_farside_tree", "farside", [
    "你梦见一棵树。",
    "树下有人坐着。",
    "你想看清是谁。",
    "醒了。",
])
mem("memory_home_lamp", "home", [
    "你梦见一盏灯。",
    "灯下有人。",
    "那人背对着你。",
    "你叫了一声。",
    "他没回头。",
])
mem("memory_common_rain", "suburb", [
    "下雨了。",
    "你听着雨声。",
    "雨声里，像有人在说话。",
    "你没听清。",
])
mem("memory_common_hand", "oldtown", [
    "你把手举起来。",
    "手上什么都没有。",
    "你握了握。",
    "空的。",
])
mem("memory_common_road", "mountain", [
    "你梦见一条路。",
    "路上没人。",
    "你一直走。",
    "走了一夜。",
])
mem("memory_common_water", "ferry", [
    "水声。",
    "一直有水声。",
    "你听着，睡着了。",
])
mem("memory_common_door", "farside", [
    "你梦见一扇门。",
    "门关着。",
    "你敲了敲。",
    "没人应。",
])
mem("memory_common_light", "home", [
    "你梦见一点光。",
    "光很小。",
    "你朝它走。",
    "它一直在那儿。",
])


def main():
    with io.open(PATH, "r", encoding="utf-8") as f:
        data = json.load(f)

    by_id = {s["id"]: s for s in data["stories"]}
    tailed = 0
    for sid, extra in BANTER_TAILS.items():
        s = by_id.get(sid)
        if not s:
            continue
        lines = s.setdefault("lines", [])
        for e in extra:
            if e not in lines:
                lines.append(e)
        tailed += 1

    existing = {s["id"] for s in data["stories"]}
    added = 0
    for s in NEW:
        if s["id"] in existing:
            continue
        data["stories"].append(s)
        existing.add(s["id"])
        added += 1

    with io.open(PATH, "w", encoding="utf-8", newline="\n") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)

    cn = 0
    for s in data["stories"]:
        for line in s.get("lines", []):
            cn += sum(1 for ch in line if "\u4e00" <= ch <= "\u9fa5")
        cn += sum(1 for ch in s.get("title", "") if "\u4e00" <= ch <= "\u9fa5")

    print("banter_tailed=%d added=%d total=%d hanzi=%d avg=%.1f"
          % (tailed, added, len(data["stories"]), cn, cn / len(data["stories"])))


if __name__ == "__main__":
    main()
