# 哈罗德: rifle marksman (art faces right)
import anims as A

CFG = {
 "id": "harold", "sprite": "sprite_harold.png", "height_px": 396,
 "face": 1,
 "layers": [
  {"name": "gun", "poly": [(96,80),(126,66),(130,54),(178,54),(238,90),(304,96),(304,232),(236,232),(232,126),(168,124),(150,140),(96,132),(78,112),(80,90)],
   "z": 0.14, "thick": 0.05, "bones": ["gun"], "inpaint": True},
  {"name": "head", "poly": [(82,0),(150,0),(152,56),(128,62),(122,80),(96,82),(84,56)],
   "z": 0.05, "thick": 0.09, "bones": ["head"], "inpaint": True},
  {"name": "torso", "poly": None, "z": 0.0, "thick": 0.12,
   "bones": ["spine","chest","thigh_l","thigh_r","shin_l","shin_r"], "wpow": 3.0,
   "wscale": {"thigh_l": 1.6, "thigh_r": 1.6, "shin_l": 0.9, "shin_r": 0.9}},
  {"name": "leg_l", "poly": [(56,292),(118,292),(118,396),(48,396)],
   "extend": [(62,240),(118,240),(118,300),(62,300)], "mist_y": 338,
   "z": -0.05, "thick": 0.06, "bones": ["thigh_l","shin_l","foot_l"]},
  {"name": "leg_r", "poly": [(134,292),(206,292),(214,396),(138,396)],
   "extend": [(138,240),(196,240),(200,300),(138,300)], "mist_y": 338,
   "z": -0.07, "thick": 0.06, "bones": ["thigh_r","shin_r","foot_r"]},
 ],
 "body_poly": [(40,70),(170,70),(185,180),(205,290),(45,300),(35,150)],
 "bones": {
  "hips": ((125,230),(122,195),None),
  "spine": ((122,195),(118,140),"hips"),
  "chest": ((118,140),(115,78),"spine"),
  "head": ((115,76),(116,10),"chest"),
  "gun": ((108,92),(250,108),"chest"),
  "thigh_l": ((95,236),(88,305),"hips"),
  "shin_l": ((88,305),(84,360),"thigh_l"),
  "foot_l": ((84,360),(78,382),"shin_l"),
  "thigh_r": ((160,236),(170,305),"hips"),
  "shin_r": ((170,305),(176,365),"thigh_r"),
  "foot_r": ((176,365),(190,386),"shin_r"),
 },
 "style": "ranged_rifle", "mist_y": 338,
 "view": A.VIEW["ranged_rifle"],
 "anims": A.ANIMS["ranged_rifle"],
}
