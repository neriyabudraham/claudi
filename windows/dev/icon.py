# Makes Resources/claudi.ico from the picture of Claudi. Needs Pillow.
from PIL import Image
im=Image.open('/a/claudi.png').convert('RGBA'); print(im.size, im.getpixel((2,2)), im.getbbox(), im.split()[3].getbbox())
b=im.split()[3].getbbox(); im=im.crop(b); s=max(im.size); q=Image.new('RGBA',(s,s),(0,0,0,0)); q.paste(im,((s-im.width)//2,(s-im.height)//2))
q=q.resize((256,256),Image.LANCZOS); q.save('/o/claudi.ico',sizes=[(n,n) for n in (16,20,24,32,40,48,64,128,256)]);
