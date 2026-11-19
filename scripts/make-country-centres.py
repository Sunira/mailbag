#!/usr/bin/env python3
"""Prints the country centres table in Mailbag/Model/CountryCentres.swift.

Projects each country in Mailbag/Resources/WorldMap.json (Equal Earth, fitted between
north Greenland and Cape Horn) back to latitude and longitude: the centroid of its
largest outline, or its dot. Usage: scripts/make-country-centres.py OUTPUT.txt"""
import json, math, sys
A1,A2,A3,A4=1.340264,-0.081106,0.000893,0.003796
M=math.sqrt(3)/2
def fwd(lat,lon):
    p=math.radians(lat); l=math.radians(lon)
    th=math.asin(M*math.sin(p)); t2=th*th; t6=t2**3
    x=2*math.sqrt(3)*l*math.cos(th)/(3*(9*A4*t6*t2+7*A3*t6+3*A2*t2+A1))
    y=A4*t6*t2*th*0+ th*(A1+A2*t2+t6*(A3+A4*t2))
    return x,y
k=1000/(2*fwd(0,180)[0])
Ytop=fwd(83.63,0)[1]; Ybot=fwd(-55.98,0)[1]
b=439.1/(Ytop-Ybot); a=b*Ytop
def inv(px,py):
    Y=(a-py)/b; X=(px-500)/k
    th=Y
    for _ in range(30):
        t2=th*th;t6=t2**3
        f=th*(A1+A2*t2+t6*(A3+A4*t2))-Y
        fp=A1+3*A2*t2+t6*(7*A3+9*A4*t2)
        th-=f/fp
    t2=th*th;t6=t2**3
    lon=X*3*(9*A4*t6*t2+7*A3*t6+3*A2*t2+A1)/(2*math.sqrt(3)*math.cos(th))
    lat=math.asin(math.sin(th)/M)
    return math.degrees(lat), math.degrees(lon)
d=json.load(open('Mailbag/Resources/WorldMap.json'))
out={}
for c,rings in d['shapes'].items():
    best=None
    for r in rings:
        pts=list(zip(r[0::2],r[1::2])); A=cx=cy=0
        for (x1,y1),(x2,y2) in zip(pts,pts[1:]+pts[:1]):
            cr=x1*y2-x2*y1; A+=cr; cx+=(x1+x2)*cr; cy+=(y1+y2)*cr
        if A==0: continue
        if best is None or abs(A)>abs(best[0]): best=(A,cx/(3*A),cy/(3*A))
    out[c]=inv(best[1],best[2])
for c,p in d['dots'].items(): out[c]=inv(*p)
lines=',\n'.join(f'        "{c}": ({lat:.1f}, {lon:.1f})' for c,(lat,lon) in sorted(out.items()))
open(sys.argv[1],'w').write(lines+'\n')
