# 布拉姆: heavy melee, anchor (front-facing art)
import anims as A

CFG = {
 "id": "bram", "sprite": "sprite_bram.png", "height_px": 396,
 "face": 0,   # 0 = front-facing art, 1 = art faces right
 # layers: front-most first. poly = region that belongs to the layer (intersected with alpha).
 # z = depth offset (+ toward camera), thick = inflation depth (world), bones = bones allowed in weights
 "layers": [
  {"name": "weapon", "poly": [(98,198),(150,198),(152,250),(150,300),(155,345),(148,396),(15,396),(15,240),(95,240)],
   "z": 0.16, "thick": 0.05, "bones": ["weapon"]},
  {"name": "arm_l", "poly": [(112,84),(168,84),(166,130),(156,170),(152,222),(100,222),(102,150),(110,110)],
   "z": 0.11, "thick": 0.07, "bones": ["upperarm_l","forearm_l","hand_l"], "inpaint": True},
  {"name": "arm_r", "poly": [(216,86),(252,88),(262,130),(270,175),(270,222),(232,222),(232,178),(224,130)],
   "z": -0.02, "thick": 0.07, "bones": ["upperarm_r","forearm_r","hand_r"], "inpaint": True},
  {"name": "head", "poly": [(162,0),(230,0),(232,72),(200,80),(165,76)],
   "z": 0.06, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine","chest","thigh_l","thigh_r","shin_l","shin_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 1.6, "thigh_r": 1.6, "shin_l": 0.9, "shin_r": 0.9}},
  {"name": "leg_l", "poly": [(182,226),(197,226),(197,300),(198,396),(138,396),(140,296),(182,296)],
   "extend": [(148,240),(197,240),(197,300),(148,300)],
   "z": -0.05, "thick": 0.06, "bones": ["thigh_l","shin_l","foot_l"]},
  {"name": "leg_r", "poly": [(197,226),(214,226),(216,292),(262,296),(285,396),(198,396),(197,300)],
   "extend": [(197,240),(245,240),(250,300),(197,300)],
   "z": -0.07, "thick": 0.06, "bones": ["thigh_r","shin_r","foot_r"]},
 ],
 # body silhouette where hidden pixels behind front layers get inpainted (torso layer)
 "body_poly": [(150,80),(245,80),(250,230),(275,300),(150,300),(148,150)],
 "bones": {   # name: (head_xy, tail_xy, parent)
  "hips": ((190,222),(190,190),None),
  "spine": ((190,190),(190,140),"hips"),
  "chest": ((190,140),(190,82),"spine"),
  "head": ((192,80),(194,8),"chest"),
  "upperarm_l": ((146,98),(128,156),"chest"),
  "forearm_l": ((128,156),(122,200),"upperarm_l"),
  "hand_l": ((122,200),(120,218),"forearm_l"),
  "weapon": ((122,205),(90,330),"hand_l"),
  "upperarm_r": ((232,98),(246,150),"chest"),
  "forearm_r": ((246,150),(253,198),"upperarm_r"),
  "hand_r": ((253,198),(256,216),"forearm_r"),
  "thigh_l": ((172,226),(162,305),"hips"),
  "shin_l": ((162,305),(158,368),"thigh_l"),
  "foot_l": ((158,368),(148,392),"shin_l"),
  "thigh_r": ((212,226),(226,305),"hips"),
  "shin_r": ((226,305),(236,364),"thigh_r"),
  "foot_r": ((236,364),(262,386),"shin_r"),
 },
 "style": "melee_heavy",
 "view": A.VIEW["melee_heavy"],
 "anims": A.ANIMS["melee_heavy"],
}
