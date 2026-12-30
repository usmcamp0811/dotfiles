"""Draws the poster "We're already walking here" from the last seven full days of counts.

The review page draws it again when these days change, see review.py. To look at a change of the design, from the built package
(the build adds the fonts):

python3 already_walking_here.py history.json poster.html     history.json is the answer of https://dementstreet.com/api/history

The poster is a page of WIDTH x HEIGHT; at scale 2 it is the 2400 pixel picture. Only the standard library is used.
Everything that changes with the counts comes from week(); the "Current as of" date is the last full day counted.
"""
import base64,json,sys
from datetime import date
from pathlib import Path

HERE=Path(__file__).resolve().parent
WIDTH,HEIGHT=1200,1855
FONTS={400:'regular',600:'semibold',700:'bold',800:'extrabold'}
TEAL,RED,Y,INK,W,OR,BIKE='#0e6b75','#a82c17','#ffd23b','#1d1c22','#ffffff','#ff7a00','#c48a00'

def week(history):
  """What the poster shows. A ValueError when it cannot be drawn: the last poster then stays."""
  if history['sample']: raise ValueError('made-up numbers')
  days=[d for d in history['days'] if d['date'] not in history['incomplete']][-7:]
  if len(days)!=7: raise ValueError('needs seven full days')
  hours=lambda k:[sum(d[k][h] for d in days) for h in range(24)]
  first,last=(date.fromisoformat(days[i]['date']) for i in (0,-1))
  if (last-first).days!=6: raise ValueError('a day is missing from the last seven')
  if not sum(hours('person')): raise ValueError('nobody on foot in seven days: the camera probably failed')
  return {'first':first,'as_of':last,'person':hours('person'),'bicycle':hours('bicycle'),'cars':sum(hours('car')),'dogs':sum(d['dog'] for d in days)}

walker=lambda c:f'<g fill="{c}" stroke="{c}" stroke-linecap="round" stroke-linejoin="round"><circle cx="15" cy="6" r="5" stroke="none"/><path d="M15 15L14 31" stroke-width="8"/><path d="M14 32L20 42L21 54M14 32L10 43L4 53" fill="none" stroke-width="5"/><path d="M15 16L22 25L27 27M14 16L7 23L6 30" fill="none" stroke-width="3.6"/></g>'
bike=lambda c:f'<g fill="none" stroke="{c}" stroke-width="3.6" stroke-linecap="round" stroke-linejoin="round"><circle cx="13" cy="42" r="11"/><circle cx="51" cy="42" r="11"/><path d="M13 42L23 27H43L51 42M23 27L31 42L43 27M31 42H13M43 27L41 20H47"/><path d="M24 23L33 11" stroke-width="7"/><path d="M33 12L43 21M25 24L34 31L31 41" stroke-width="4"/><circle cx="37" cy="4" r="4.5" fill="{c}" stroke="none"/></g>'
dog=lambda c:f'<g fill="{c}" stroke="{c}" stroke-linecap="round" stroke-linejoin="round"><path d="M12 34H34" stroke-width="10"/><path d="M10 36V53M15 38V53M32 38V53M37 36V53M9 32L3 23" fill="none" stroke-width="3.8"/><path d="M36 32L42 23H49" fill="none" stroke-width="8"/><path d="M40 20L38 29" stroke-width="4"/></g>'
day_name=lambda d:f'{d:%B} {d.day}'
hour_name=lambda h:f'{h%12 or 12} {"AM" if h<12 else "PM"}'
key=lambda col,x:f'<span style="display:inline-flex;align-items:center;gap:9px;margin-right:26px"><i style="width:18px;height:18px;border-radius:4px;background:{col}"></i>{x}</span>'
band=lambda y,h,bg,fg,x,pad:f'<section style="position:absolute;left:0;top:{y}px;width:1200px;height:{h}px;box-sizing:border-box;padding:{pad}px 56px 0;background:{bg};color:{fg}">{x}</section>'

def icons(draw,n,w,rows):
  """n drawings, w wide each, in at most that many rows; they get smaller when they do not fit. Returns the drawing and its height."""
  per=max(1088//w,-(-n//rows));k=min(1,1088/(w*per))
  return f'<g transform="scale({k:.3f})">'+''.join(f'<g transform="translate({i%per*w},{i//per*66})">{draw}</g>' for i in range(n))+'</g>',-(-n//per)*66*k

def chart(people,bikes,w,h):
  tot=[a+b for a,b in zip(people,bikes)];step=next(s for s in (5,10,20,25,50,100,200,500,1000) if max(tot)<=4*s);m=max(1,-(-max(tot)//step))*step
  y=lambda v:h-30-v/m*(h-44);cw=(w-60)/16;s=''
  for v in range(0,m+1,step): s+=f'<path d="M46 {y(v):.1f}H{w}" stroke="#d9d5c8" stroke-width="1.5"/><text x="37" y="{y(v)+6:.1f}" text-anchor="end" font-size="18" fill="{INK}">{v}</text>'
  for h_ in range(6,22):
    x=46+(h_-6)*cw;base=0
    for v,col in ((people[h_],TEAL),(bikes[h_],BIKE)):
      if v: s+=f'<rect x="{x+3:.1f}" y="{y(base+v):.1f}" width="{cw-6:.1f}" height="{max(1,y(base)-y(base+v)-(2 if base else 0)):.1f}" rx="3" fill="{col}"/>';base+=v
    if h_%3==0: s+=f'<text x="{x+cw/2:.1f}" y="{h-6}" text-anchor="middle" font-size="18" fill="{INK}">{hour_name(h_)}</text>'
  return f'<svg role="img" aria-label="People on foot and on bikes by hour" width="{w}" height="{h}" viewBox="0 0 {w} {h}" style="display:block">{s}</svg>'

def poster(d):
  P,B=d['person'],d['bicycle'];p,b,g,c=sum(P),sum(B),d['dogs'],d['cars']
  as_of=f'{day_name(d["as_of"])}, {d["as_of"].year}'
  first=day_name(d['first'])+(f', {d["first"].year}' if d['first'].year!=d['as_of'].year else '')
  holiday=', including Christmas' if any(d['first']<=date(y,12,25)<=d['as_of'] for y in (d['first'].year,d['as_of'].year)) else ''
  s1,r1=icons(walker(W),p,34,6);s2,r2=icons(bike(Y),b,64,1);s3,r3=icons(dog(OR),g,56,1)
  r1,r2,r3=round(r1),round(r2),round(r3);wall=r1+r2+r3+20
  people=f'<svg role="img" aria-label="{p} walkers, {b} bicycles and {g} dogs, one drawing for each time one went by" width="1088" height="{wall}" viewBox="0 0 1088 {wall}" style="display:block">{s1}<g transform="translate(0,{r1+10})">{s2}</g><g transform="translate(0,{r1+r2+10})">{s3}</g></svg>'
  y=350+wall+142;daytime=sum(P[9:18])+sum(B[9:18])
  body=band(0,350,TEAL,W,f'''<h1>We’re already<br><span style="color:{Y}">walking here.</span></h1>
<p style="position:absolute;right:56px;top:46px;font-size:20px;line-height:26px;color:#d3e8ea">Current as of <span id="as-of">{as_of}</span></p>
<p style="font-size:29px;line-height:37px;margin-top:14px">In one week, a camera on Dement Street counted people passing on foot <b>{p:,} times.</b> That’s about <b>{round(p/7)} a day.</b></p>''',38)
  body+=band(350,wall+142,INK,W,f'<p style="font-size:24px;font-weight:700;margin-bottom:18px">Each drawing is one time somebody went by.</p>{people}<p style="font-size:26px;font-weight:700;margin-top:4px">{key(W,f"{p:,} on foot")}{key(Y,f"{b} on bikes")}{key(OR,f"{g} dogs")}</p>',26)
  body+=band(y,1454-y,'#fffdf6',INK,f'<h2 style="font-size:40px;line-height:48px">People are out all day.</h2><p style="margin:2px 0 12px">{daytime} of those {p+b} passes on foot or by bike were between 9 AM and 6 PM. &nbsp; {key(TEAL,"On foot")}{key(BIKE,"On bikes")}</p>{chart(P,B,1088,1454-y-130)}',24)
  body+=band(1454,262,RED,W,f'<div style="display:grid;grid-template-columns:1fr 1fr;gap:56px"><div><div style="font-size:92px;line-height:92px;font-weight:800;color:{Y}">{c:,}</div><p style="font-size:27px;line-height:34px">cars drove by in the same week, on the same street.</p></div><div><h2 style="font-size:38px;line-height:46px">The walkers are here.<br>The walkway isn’t.</h2><p style="margin-top:8px">The sidewalk on Dement comes in pieces. Where it runs out, people walk in the road.</p></div></div>',34)
  body+=band(1716,139,Y,INK,f'<div style="display:flex;align-items:center;gap:28px;height:139px">{(HERE/"site/img/street-qr.svg").read_text()}<div><h2 style="font-size:34px;line-height:38px">Give us the choice to walk. Start with Dement Street.</h2><p style="font-size:20px;line-height:26px;font-weight:700">See the live counts and the plan at dementstreet.com</p><p style="font-size:13.5px;line-height:17px;margin-top:3px">Camera counts, {first} to {as_of}{holiday}. A pass is not a different person: there and back counts twice. The camera can miss people, and probably misses cars after dark.</p></div></div>',0)
  fonts=''.join(f"@font-face{{font-family:Overpass;font-weight:{n};src:url(data:font/otf;base64,{base64.b64encode((HERE/f'fonts/overpass-{name}.otf').read_bytes()).decode()})}}" for n,name in FONTS.items())
  return f'<!doctype html><html lang="en"><meta charset="utf-8"><title>We’re already walking here</title><style>{fonts}*{{box-sizing:border-box}}body{{margin:0}}h1,h2,p{{margin:0}}h1,h2{{font-weight:800}}h1{{font-size:100px;line-height:100px;letter-spacing:-1px}}svg text{{font-family:Overpass,sans-serif}}</style><div style="position:relative;width:1200px;height:1855px;overflow:hidden;font-family:Overpass,sans-serif;font-size:24px;line-height:31px">{body}</div></html>'

if __name__=='__main__':
  Path(sys.argv[2]).write_text(poster(week(json.load(open(sys.argv[1])))),encoding='utf-8')
