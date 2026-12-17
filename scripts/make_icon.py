# Draws the placeholder app icon. Run: python3 scripts/make_icon.py, then copy AppIcon.png into
# HabitTracker/ and HabitWatch/ Assets.xcassets/AppIcon.appiconset/.
from PIL import Image, ImageDraw
S=4096
img=Image.new('RGB',(S,S))
top=(52,199,120); bot=(22,130,88)
d=ImageDraw.Draw(img)
for y in range(S):
    t=y/(S-1)
    d.line([(0,y),(S,y)],fill=tuple(int(top[i]+(bot[i]-top[i])*t) for i in range(3)))
c=S/2; R=S*0.33; w=S*0.068
d.ellipse([c-R,c-R,c+R,c+R],outline='white',width=int(w))
# check mark inside the ring
pts=[(c-S*0.165,c+S*0.005),(c-S*0.045,c+S*0.125),(c+S*0.175,c-S*0.12)]
lw=int(S*0.075)
d.line(pts,fill='white',width=lw,joint='curve')
for p in (pts[0],pts[2]):
    d.ellipse([p[0]-lw/2,p[1]-lw/2,p[0]+lw/2,p[1]+lw/2],fill='white')
img.resize((1024,1024),Image.LANCZOS).save('AppIcon.png')
