"""Portrait social card generated from actual evidence; no simulated values."""
import io
from PIL import Image,ImageDraw,ImageFont,ImageOps

def card(image, count, subtitle, note, neural=None):
    canvas=Image.new("RGB",(1080,1350),"#081820")
    draw=ImageDraw.Draw(canvas)
    def font(n):
        try:return ImageFont.truetype("DejaVuSans.ttf",n)
        except OSError:return ImageFont.load_default(size=n)
    def label(x,y,t,n,color="#e1fff6"):
        draw.text((x,y),str(t),font=font(n),fill=color)
    draw.rounded_rectangle((32,32,1048,1318),radius=30,outline="#28565c",width=2)
    label(64,65,"SUPINA / IDENTITY INTELLIGENCE",26,"#58ead3")
    label(64,124,"AI CORE",80)
    label(64,226,subtitle,30,"#b4d2d7")
    picture=ImageOps.contain(image.convert("RGB"),(952,590))
    canvas.paste(picture,((1080-picture.width)//2,300+(590-picture.height)//2))
    draw.rounded_rectangle((64,918,1016,1150),radius=20,fill="#102b35",outline="#28565c",width=2)
    label(90,940,"GEOMETRIC EVIDENCE",24,"#58ead3")
    label(90,980,count,78)
    label(90,1084,"RANSAC-verified connections",27,"#b4d2d7")
    if neural is not None:
        label(600,965,"MLP PAIR SCORE",24,"#58ead3")
        label(600,1007,f"{neural:.3f}",50)
        label(600,1084,"Not a probability",22,"#b4d2d7")
    label(64,1184,note,23,"#b4d2d7")
    label(64,1240,"RESEARCH SYSTEM / brain.streamlit.app",24,"#58ead3")
    out=io.BytesIO();canvas.save(out,format="PNG");return out.getvalue()
