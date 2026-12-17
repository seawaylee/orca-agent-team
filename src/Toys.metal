// A small orthographic studio, with the ground at y = 0 and +Z facing the viewer.
// All geometry, markings and lighting are procedural; there are no textures to download.
#include <metal_stdlib>
using namespace metal;

enum Action { Idle, Typing, Calling, Cheer, Sleep, Hello, Quiet };
constant uint Whale = 4;
enum Pigment {
    Ink, Joint, Silver, Pearl, Chalk, Ocean, Sky, Ice, Glass, Aqua, Mint,
    Grape, Lilac, Berry, Peach, Mango, Honey, Tangerine, Ginger, Biscuit, Forest,
    Lagoon, Pink, Amber, Pupil, Shine, Blush, CyanLED, MintLED, YellowLED, GlassSpace
};
struct Uniforms { uint who, action; float phase; uint samples; };
struct Pose {
    uint who, action;
    float t, beat, lift, tilt, yaw, pitch, chest, look, blink, wag, sip, ear, hop;
    float2 paws;
};
constant float tau = 6.28318530718;
float2 turn(float2 p, float a) {
    float s = sin(a), c = cos(a);
    return float2(c*p.x-s*p.y,s*p.x+c*p.y);
}
float sq(float a) { return a*a; }
float pulse(float x, float radius) { return 1.0-smoothstep(0.0,radius,abs(x)); }

Pose animate(constant Uniforms &u) {
    Pose a;
    a.who = u.who; a.action = u.action;
    float f = u.phase, t = f*tau;
    a.t = t;
    a.beat = sin(t);
    a.lift = u.who==Whale ? .174+.058*sin(t) : u.who==1 ? .075+.061*sin(t) : 0;
    a.chest = .033*sin(t);
    a.tilt = .055*cos(t);
    a.yaw = (u.who%2==0 ? .22 : -.22)+.085*sin(t);
    a.pitch = .018+.046*cos(t);
    a.look = .035*tanh(3.0*sin(t));
    a.blink = pulse(f-.76,.048);
    a.wag = sin(t*2.0+.9);
    a.sip = 0;
    a.hop = 0;
    a.ear = .204*pulse(f-.28,.09);
    a.paws = 0;
    switch (u.action) {
        case Idle:
            a.sip = pulse(f-.5,.21);
            a.pitch += a.sip*.055;
            a.blink = max(a.blink,pulse(f-.50,.056));
            a.tilt += .045;
            break;
        case Typing:
            a.pitch = .158-.193*pulse(f-.65,.18)+.036*sin(t*4);
            a.yaw *= .62;
            a.look = .042*sin(t*2);
            a.paws = .5+.5*float2(sin(6*t),sin(6*t+2.7));
            a.chest *= .45;
            a.lift *= .55;
            a.blink = pulse(f-.36,.055);
            break;
        case Calling: case Hello:
            a.tilt = -.107+.074*cos(t);
            a.yaw = -.16+.11*sin(t);
            a.paws.y = sin(3*t);
            break;
        case Cheer: {
            float j = saturate((f-.18)/.51);
            a.hop = 4.*j*(1.-j);
            a.lift += (u.who==1 || u.who==Whale ? .130:.238)*a.hop;
            a.chest = .025*a.hop-.097*(pulse(f-.115,.11)+pulse(f-.742,.10));
            a.pitch -= .095*a.hop;
            a.tilt = -.11*sin(t);
            break;
        }
        case Sleep:
            a.chest = -.066+.032*sin(t);
            a.lift *= .48;
            a.yaw = -.12;
            a.tilt = -.135+.035*cos(t);
            a.pitch = .23+.055*sin(t);
            a.wag *= .22;
            a.ear *= .45;
            a.blink = 1;
            break;
        default: break;
    }
    return a;
}

// Solid primitives. Each query returns distance and a material index.
typedef float2 Hit;
void add(thread Hit &h,float d,int mat) {
    if (d<h.x) h = float2(d,float(mat));
}
float blend(float a,float b,float k){
    return min(a,b)-.25*k*sq(saturate(1-abs(a-b)/k));
}
float ball(float3 p,float r) { return length(p)-r; }
float oval(float3 p,float3 r) {
    float3 q=p/r;
    return (dot(q,q)-length(q))/max(.0001,length(q/r));
}
float box(float3 p,float3 r,float b) {
    float3 v=abs(p)-r+b;
    return length(max(v,0.0))+min(max(v.x,max(v.y,v.z)),0.0)-b;
}
float capsule(float3 p,float3 a,float3 b,float r) {
    float3 v=p-a,w=b-a;
    return length(v-w*saturate(dot(v,w)/dot(w,w)))-r;
}
float pill(float3 p,float radius,float halfHeight,float bevel) {
    float2 d=abs(float2(length(p.xz),p.y))-float2(radius,halfHeight)+bevel;
    return min(max(d.x,d.y),0.)+length(max(d,0.))-bevel;
}
float ring(float3 p,float radius,float thickness) {
    return length(float2(length(p.xz)-radius,p.y))-thickness;
}
float taper(float3 p,float height,float r0,float r1) {
    float t=clamp(p.y,0.,height);
    return (length(float2(length(p.xz),p.y-t))-mix(r0,r1,t/height))*.86;
}
float3 symmetrical(float3 p){return float3(abs(p.x),p.yz);}
float3 side(float3 p,float x,float y,float z) {
    return symmetrical(p)-float3(x,y,z);
}

// A glass face with a little reflected light inside the display.
void display(thread Hit &h,float3 p,Pose a,bool space) {
    int led = space ? MintLED:CyanLED;
    float3 q=p;
    q.x-=a.look;
    // Bend the inlays back onto the curved visor.
    q.z += (space?.534:.132)*sq(p.x)+(space?.841:.17)*sq(p.y);
    float3 eye=side(q,space?.253:.25,.012,0);
    if(a.action==Cheer || a.action==Sleep) {
        eye.y -= (a.action==Cheer?1.:-.68)*(.04-5.8*sq(eye.x));
        add(h,box(eye,float3(.102,.024,.023),.022)*.65,led);
    } else {
        float halfH=mix(.141,.025,a.blink);
        eye.xy=turn(eye.xy,a.action==Calling ? -.15:0.);
        float rounding=min(halfH,.065);
        eye.y=max(abs(eye.y)-halfH+rounding,0.);
        add(h,oval(eye,float3(.070,rounding,.039)),led);
    }
    float3 smile=q;
    smile.y+=.116-(a.action==Sleep?0.:2.85)*sq(smile.x);
    if(a.action==Calling) add(h,oval(q+float3(0,.092,0),float3(.043,.053,.033)),led);
    else add(h,box(smile,float3(.089,.020,.027),.019)*.8,led);
    add(h,oval(side(q,.406,-.120,0),float3(.056,.026,.024)),space?Blush:Aqua);
}

void robot(thread Hit &h,float3 p,Pose a) {
    float3 q=symmetrical(p);
    float3 shell=p;
    shell.z+=.090*sq(p.x)+.08*sq(p.y);
    add(h,box(shell,float3(.875,.666,.654),.385),Ocean);
    add(h,box(shell-float3(0,-.016,.323),float3(.826,.610,.366),.326),Sky);
    add(h,box(shell-float3(0,-.033,.51),float3(.766,.538,.204),.196),Ice);
    float3 face=p-float3(0,-.037,.766);
    face.z+=.132*sq(face.x)+.17*sq(face.y);
    add(h,box(face+float3(0,0,.196),float3(.728,.485,.196),.188),Glass);
    if(face.z>-.07) display(h,p-float3(0,-.037,.769),a,false);
    // Ceramic ear cups, gold hinges and a sprung aerial.
    float3 cup=q-float3(.843,-.039,-.013);
    add(h,pill(cup.yxz,.354,.106,.045),Joint);
    add(h,pill(cup.yxz-float3(0,.097,0),.316,.112,.064),Sky);
    add(h,pill(cup.yxz-float3(0,.2,0),.212,.031,.028),Ocean);
    add(h,pill(cup.yxz-float3(0,.231,0),.094,.020,.016),Honey);
    float3 root=float3(-.21,.59,-.06);
    float3 end=root+float3(-.121+.040*a.wag,.31+.019*a.beat,-.01);
    add(h,capsule(p,root,end,.042),Joint);
    add(h,pill(p-root-float3(0,.056,0),.139,.075,.04),Ocean);
    add(h,ball(p-end,.113),Mango);
    // A contrasting ceramic inlay across the crown.
    add(h,box(p-float3(0,.606,.286),float3(.182,.055,.133),.048),Ice);
}

void astronaut(thread Hit &h,float3 p,Pose a) {
    float3 q=symmetrical(p);
    add(h,oval(p,float3(.916,.815,.844)),Pearl);
    add(h,oval(p-float3(0,-.016,.37),float3(.821,.657,.568)),Silver);
    add(h,oval(p-float3(0,-.024,.421),float3(.788,.623,.561)),Joint);
    add(h,oval(p-float3(0,-.026,.445),float3(.764,.595,.557)),GlassSpace);
    if (p.z>.80) display(h,p-float3(0,-.03,1.008),a,true);
    float3 cup=q-float3(.889,-.03,-.04);
    add(h,pill(cup.yxz,.328,.109,.052),Forest);
    add(h,pill(cup.yxz-float3(0,.085,0),.284,.091,.071),Mint);
    add(h,pill(cup.yxz-float3(0,.166,0),.176,.047,.036),Pearl);
    // A miniature planetary orbit, tipped to reveal the far side.
    float3 halo=p-float3(.006,.806,0);
    halo.xy=turn(halo.xy,-.20);
    halo.yz=turn(halo.yz,-.048);
    add(h,ring(halo,.678,.034),Honey);
    add(h,ball(halo-float3(.602,.0,.312),.096),Mango);
}

// Plush ears are tapered in cross section, with an inset pink lining.
void ears(thread Hit &h,float3 p,Pose a,bool fox) {
    float3 e=side(p,fox?.505:.547,fox?.316:.295,.006);
    e.xy=turn(e.xy,.305 + (p.x>0 ? a.ear : -.04*a.wag));
    e.z*=1.19;
    float len=fox?.552:.492;
    float outer=taper(e,len,.349,.092);
    int border=fox?(e.y>.367?Berry:Tangerine):Grape;
    add(h,outer*.77,border);
    float3 inner=e-float3(0,.073,.183);
    add(h,taper(inner,len-.105,.219,.045)*.76,fox?Peach:Pink);
}
// The moving eyelids and glass highlights follow each head.
void eyesAt(thread Hit &h,float3 p,Pose a,float3 center,int iris) {
    float3 eyes=side(p-float3(a.look*.37,0,0),center.x,center.y,center.z);
    eyes.xz=turn(eyes.xz,.318);
    float openness=1.-a.blink;
    if (a.action==Cheer || a.action==Sleep || openness<.15) {
        eyes.y-=(a.action==Cheer?1.:-.8)*(.047-3.85*sq(eyes.x));
        add(h,box(eyes,float3(.13,.025,.044),.024)*.68,Ink);
    } else {
        float ht=mix(.036,.17,openness);
        add(h,oval(eyes,float3(.139,ht,.072)),Ink);
        add(h,oval(eyes-float3(0,-.016,.025),float3(.119,.85*ht,.058)),iris);
        add(h,oval(eyes-float3(0,.009,.05),float3(.10,.837*ht,.046)),Pupil);
        if (openness>.68) {
            add(h,ball(eyes-float3(p.x<0?.025:-.027,.063,.091),.041),Shine);
            add(h,ball(eyes-float3(p.x<0?-.040:.040,-.031,.091),.016),Shine);
        }
    }
}
void animal(thread Hit &h,float3 p,Pose a,bool fox) {
    ears(h,p,a,fox);
    float3 q=symmetrical(p);
    float mass=oval(p,float3(.871,.687,.688));
    float3 cheek=q-float3(.485,-.187,.188);
    float ch=oval(cheek,float3(.397,.304,.383));
    int coat=fox?Tangerine:Lilac;
    if (fox) {
        float3 e=cheek-float3(.275,.062,0.);
        e.xy=turn(e.xy,-.28);
        ch=blend(ch,oval(e,float3(.209,.127,.166)),.115);
        if(p.y<-.176+.128*p.x*p.x-.070*cos(p.x*5.)) coat=Biscuit;
    } else {
        if (p.y>.38 && abs(q.x-.258)<.063 && p.y>.37+11.*sq(q.x-.258)) coat=Grape;
        if (p.y>.308+10.0*sq(p.x)) coat=Grape;
    }
    add(h,blend(mass,ch,.142),coat);
    // Muzzle lobes, nose and lower lip.
    float3 muzzle=q-float3(.118,-.225,.573);
    add(h,blend(oval(muzzle,float3(.227,.159,.16)),oval(p-float3(0,-.311,.512),float3(.25,.133,.167)),.055),fox?Chalk:Biscuit);
    add(h,oval(p-float3(0,-.12,.751),float3(.078,.053,.049)),fox?Ink:Berry);
    float3 lip=side(p,.065,-.223,.732);
    lip.y-=5.8*sq(lip.x);
    add(h,box(lip,float3(.067,.016,.018),.015)*.79,Ink);
    eyesAt(h,p,a,float3(.342,.001,.628),fox?Berry:Amber);
    float3 brow=side(p,.354,.245,.588);
    brow.xy=turn(brow.xy,a.action==Calling?.42:-.04);
    add(h,oval(brow,float3(.069,.031,.028)),fox?Biscuit:Grape);
    float3 blush=side(p,.521,-.140,.586);
    blush.xz=turn(blush.xz,.25);
    add(h,oval(blush,float3(.091,.044,.031)),fox?Blush:Pink);
    if (!fox) {
        for(int j=0;j<2;j++) {
            float3 whisker=side(p,.755,-.112-.128*j,.463);
            whisker.xy=turn(whisker.xy,-.175+j*.36);
            whisker.xz=turn(whisker.xz,.55);
            add(h,oval(whisker,float3(.143,.024,.028)),Grape);
        }
    } else {
        float3 tuft=p-float3(-.050,.585,.184);
        tuft.xy=turn(tuft.xy,-.48);
        add(h,oval(tuft,float3(.115,.214,.145)),Ginger);
    }
}

void tail(thread Hit &h,float3 p,Pose a) {
    if (a.who==2) {
        // Sweep a curved tube through four overlapping, smoothly joined arcs.
        float3 v0=float3(.20,.345,-.252),v1=float3(.72,.252,-.342);
        float3 v2=float3(.987,.431,-.351),v3=float3(1.092+.045*a.wag,.681,-.337);
        float3 v4=float3(.998+.099*a.wag,.988+.094*a.beat,-.327);
        float cat=blend(capsule(p,v0,v1,.114),capsule(p,v1,v2,.127),.108);
        cat=blend(cat,capsule(p,v2,v3,.137),.102);
        cat=blend(cat,capsule(p,v3,v4,.150),.117);
        add(h,cat,cos((p.y-v4.y)*16.5)>.22?Grape:Lilac);
    } else if(a.who==3){
        float3 q=p-float3(.718,.629,-.245);
        q.xy=turn(q.xy,.799+a.wag*.133);
        q.x+=.42*q.y*q.y;
        float shape=blend(oval(q,float3(.355,.654,.383)),taper(q-float3(0,.26,0),.439,.222,.02),.16);
        add(h,shape*.76,q.y>.155+.066*cos(q.x*13.)?Biscuit:Tangerine);
    }
}

void outfit(thread Hit &h,float3 p,Pose a) {
    uint id=a.who;
    float3 q=symmetrical(p);
    int suit=id==0?Ocean:id==1?Pearl:id==2?Grape:Lagoon;
    int piping=id==0?Sky:id==1?Mint:id==2?Mango:Forest;
    int boots=id==0?Ice:id==1?Pearl:id==2?Lilac:Tangerine;
    float3 foot=q-float3(.25,.182-.078*a.hop,.109);
    foot.xz=turn(foot.xz,.155);
    foot.yz=turn(foot.yz,-.26*a.hop);
    add(h,capsule(q,float3(.211,.41,0),float3(.245,.13,.014),.171),id<2?Joint:suit);
    add(h,box(foot,float3(.228,.18,.313),.158),boots);
    add(h,box(foot+float3(0,.104,0),float3(.228,.076,.309),.074),id<2?Joint:id==2?Berry:Biscuit);
    float3 body=p-float3(0,.604+a.chest*.58,0);
    add(h,oval(body,float3(.480,.456,.418)),suit);
    float3 neck=body-float3(0,.295,.014);
    add(h,ring(neck,.426,.110),id==0?Sky:piping);
    if (id<2) {
        // An enamel breastplate, a small power light and a utility pack.
        add(h,box(body-float3(0,-.014,.36),float3(.259,.175,.087),.083),id==0?Ice:Silver);
        add(h,box(body-float3(0,-.007,.435),float3(.187,.108,.031),.03),Joint);
        if(id==0){
            float3 prompt=body-float3(-.065,-.008,.468);
            prompt.y=abs(prompt.y);
            add(h,capsule(prompt,float3(.029,0,0),float3(-.023,.046,0),.017),CyanLED);
            add(h,box(body-float3(.068,-.049,.468),float3(.046,.015,.017),.014),YellowLED);
        } else {
            add(h,ball(body-float3(0,-.007,.453),.067),Mango);
            float3 orbit=body-float3(0,-.007,.47);
            orbit.xy=turn(orbit.xy,-.366);
            add(h,ring(orbit,.106,.014),MintLED);
        }
        add(h,box(body+float3(0,-.035,.36),float3(.472,.417,.222),.121),piping);
    } else if(id==2){
        float3 scarf=neck-float3(-.36,-.072,.04);
        scarf.xy=turn(scarf.xy,-.155-.228*a.wag);
        add(h,box(scarf+float3(.362,.112,.155),float3(.425,.108,.074),.07),scarf.x<-.582&&scarf.x>-.643?Honey:Mango);
        add(h,ring(neck+float3(0,.084,-.008),.435,.081),Honey);
        add(h,ball(body-float3(0,.089,.438),.103),Mango);
        add(h,box(body-float3(0,.065,.529),float3(.014,.051,.017),.013),Berry);
    } else {
        add(h,box(body-float3(0,-.111,.342),float3(.237,.105,.071),.068),Forest);
        add(h,capsule(symmetrical(body),float3(.111,.222,.387),float3(.128,.036,.412),.019),Biscuit);
        add(h,ball(side(body,.127,.021,.418),.029),Mango);
    }
}

void arms(thread Hit &h,float3 p,Pose a) {
    int id=a.who;
    int sleeve=id==0?Sky:id==1?Pearl:id==2?Grape:Lagoon;
    int glove=id==0?Ice:id==1?Pearl:id==2?Lilac:Tangerine;
    for(int side=-1;side<=1;side+=2){
        float s=float(side);
        float3 shoulder=float3(.395*s,.685+a.chest,.022);
        float3 hand=float3(.576*s,.496+a.chest,.203);
        if (a.action==Typing){
            float key=side<0?a.paws.x:a.paws.y;
            hand=float3(s*(.361+.064*cos(3.*a.t+s)),.552+.143*key,.675);
        } else if(a.action==Idle) {
            hand=float3(s*.233,.590+a.chest+.422*a.sip,.68+.32*a.sip);
        } else if(a.action==Cheer) {
            hand=float3(s*(.994+.064*a.hop),.965+.345*a.hop+.063*a.wag,.351);
        } else if ((a.action==Calling || a.action==Hello) && side>0) {
            hand=float3(1.054+.124*a.paws.y,1.236-.068*a.paws.y,.421);
        } else if(a.action==Sleep){
            hand=float3(s*.158,.449,.39);
        }
        float3 elbow=mix(hand,shoulder,.55)+float3(s*.114,-.067,0);
        float3 wrist=mix(hand,elbow,.41);
        float arm=blend(capsule(p,shoulder,elbow,.145),capsule(p,elbow,wrist,.138),.044);
        add(h,arm,sleeve);
        add(h,ball(p-wrist,.149),id==0?Joint:id==1?Mint:id==2?Berry:Forest);
        add(h,oval(p-hand,float3(.168,.167,.168)),glove);
        add(h,ball(p-hand-float3(-s*.125,.04,.043),.073),glove);
    }
}

void props(thread Hit &h,float3 p,Pose a) {
    uint id=a.who;
    if (a.action==Typing) {
        float3 k=p-float3(0,.337,.76);
        k.yz=turn(k.yz,-.33);
        add(h,box(k,float3(.769,.072,.274),.058),Joint);
        int trim=id==0?Sky:(id==1 || id==Whale)?Mint:id==2?Lilac:Mango;
        add(h,box(k+float3(0,.012,0),float3(.762,.052,.28),.048),trim);
        if(abs(k.x)<.724&&abs(k.z)<.237){
            float2 key=round(k.xz/float2(.13,.15));
            float3 u=k-float3(key.x*.13,.088,key.y*.15);
            float press=(k.x<0?a.paws.x:a.paws.y);
            if(abs(abs(key.x)-3)<1.1)u.y+=.038*(1.-press);
            add(h,box(u,float3(.055,.037,.058),.018),abs(key.x)==5?Mango:(sin(key.x+a.t*3.0)>.4?Ice:Silver));
        }
    } else if(a.action==Idle){
        if(id==Whale) p-=float3(0,0,.206-.125*a.sip);
        float3 mug=p-float3(0,.632+a.chest+.422*a.sip,.699+.32*a.sip);
        mug.yz=turn(mug.yz,-.43*a.sip);
        add(h,pill(mug,.204,.195,.047),id==1?Lagoon:Chalk);
        add(h,ring(mug-float3(0,.177,0),.17,.027),Chalk);
        add(h,pill(mug-float3(0,.185,0),.151,.011,.009),Berry);
        add(h,ring((mug-float3(.204,0,0)).xzy,.092,.03),Chalk);
        add(h,oval(mug-float3(0,0,.202),float3(.061,.071,.017)),id==1?Honey:id==2?Grape:Tangerine);
    }
}

// DSH floats above the desk. The tail follows the body with a delayed beat.
void whaleTail(thread Hit &h,float3 p,Pose a) {
    float3 root=float3(-.47,.98,-.27), bend=float3(-.859,.762,-.30);
    float3 tip=float3(-1.077+.031*a.wag,1.283+.095*a.beat,-.32);
    float3 mid=mix(bend,tip,.45)-float3(.105,.097,0);
    float stem=blend(capsule(p,root,bend,.211),capsule(p,bend,mid,.137),.16);
    stem=blend(stem,capsule(p,mid,tip,.087),.134);
    float3 fin=p-tip;
    fin.xy=turn(fin.xy,-.406+.146*a.wag);
    fin.x=abs(fin.x);
    fin.xy=turn(fin.xy,-.605);
    fin.y-=1.34*sq(fin.x-.105);
    float fluke=oval(fin-float3(.17,0,0),float3(.24,.135,.119));
    add(h,blend(stem,fluke,.072),fin.x>.258+2.15*sq(fin.y) ? Sky:Ocean);
}

// A flattened paddle between the shoulder and a moving tip. A broad edge rests on the keys.
void flippers(thread Hit &h,float3 p,Pose a) {
    for(int i=-1;i<=1;i+=2) {
        float s=float(i);
        float3 root=float3(.729*s,.978+a.chest,.449);
        float3 tip=float3(1.054*s,.664+.071*a.wag,.407);
        if(a.action==Typing) {
            float press=i<0?a.paws.x:a.paws.y;
            tip=float3(s*(.306+.082*cos(3.*a.t+s)),.533+.165*press,.876);
        } else if(a.action==Idle) {
            tip=float3(s*.218,.613+a.chest+.395*a.sip,.921+.173*a.sip);
        } else if(a.action==Cheer) {
            tip=float3(1.244*s,1.32+.275*a.hop+.059*a.wag,.554);
        } else if((a.action==Calling || a.action==Hello) && i>0) {
            tip=float3(1.17+.116*a.paws.y,1.57-.114*a.paws.y,.462);
        } else if(a.action==Sleep) {
            tip=float3(.202*s,.612,.821);
        }
        float3 axis=normalize(tip-root);
        float3 across=normalize(cross(axis,float3(0,0,1)));
        float3 q=p-(root+tip)*.5;
        float3 v=float3(dot(q,axis),dot(q,across),dot(q,cross(axis,across)));
        add(h,oval(v,float3(.5*length(tip-root)+.115,.152,.142)),Sky);
    }
}

void whale(thread Hit &h,float3 p,Pose a) {
    whaleTail(h,p,a);
    flippers(h,p,a);
    props(h,p,a);
    float3 q=p-float3(.051,1.201+a.chest,.042);
    q.xy=turn(q.xy,-a.tilt);
    q.xz=turn(q.xz,.36*a.yaw);
    q.yz=turn(q.yz,-a.pitch);
    float3 cheek=side(q,.602,-.079,.65);
    cheek.xz=turn(cheek.xz,.57);
    float seam=-.048+.118*sq(q.x)-.128*exp(-sq((abs(q.x)-.414)/.243));
    int coat=q.y<seam ? Ice:Ocean;
    if(q.z>.39 && q.y<-.338-.34*sq(q.x) && abs(q.x)<.45) {
        float pleat=q.x*(1.-.50*sq(q.y));
        if(abs(pleat-round(pleat/.286)*.286)<.012)coat=Silver;
    }
    add(h,oval(q,float3(.98,.864,.838)),coat);
    eyesAt(h,q,a,float3(.387,.108,.762),Aqua);
    float3 brow=side(q,.398,.355,.675);
    brow.xy=turn(brow.xy,a.action==Calling?.42:-.12);
    brow.xz=turn(brow.xz,.387);
    add(h,oval(brow,float3(.074,.034,.029)),Ice);
    add(h,oval(cheek,float3(.111,.048,.037)),Pink);
    float3 lip=q-float3(0,-.149,.827);
    lip.z+=.42*sq(lip.x);
    if(a.action==Calling) {
        add(h,oval(lip,float3(.072,.079,.026)),Ink);
    } else {
        lip.y-=2.42*sq(lip.x);
        add(h,box(lip,float3(.139,.024,.029),.023)*.81,Ink);
    }
    // Three drops arch out of the blowhole. They settle down when the whale sleeps.
    float3 spray=q-float3(0,.821,-.084);
    float rise=a.action==Sleep?.07:.211+.044*a.wag+.036*a.hop;
    float3 jet=spray;
    jet.xy=turn(jet.xy,.16*a.beat);
    add(h,taper(jet,rise,.037,.085),Aqua);
    float3 drop=symmetrical(spray);
    drop.xy=turn(drop.xy,.948+.11*a.wag);
    add(h,taper(drop,rise+.049,.029,.079),Sky);
    if(a.action!=Sleep) {
        add(h,ball(jet-float3(0,rise+.175,0),.055),CyanLED);
        add(h,ball(drop-float3(.057,rise+.215,0),.043),Aqua);
    }
}

Hit scene(float3 world,thread const Pose &a){
    float3 p=world;
    p.y-=a.lift;
    p.xz=turn(p.xz,.64*a.yaw);
    Hit h=Hit(8,0);
    if(a.who==Whale) {
        whale(h,p,a);
        return h;
    }
    if (p.y<2.14){
        outfit(h,p,a);
        if(a.who>=2) tail(h,p,a);
        arms(h,p,a);
        props(h,p,a);
    } else h.x=p.y-1.45;
    if(p.y>.27){
        float3 q=p-float3(0,1.53+a.chest+(a.who==1?.151:0),.041);
        q.xy=turn(q.xy,-a.tilt);
        q.xz=turn(q.xz,.36*a.yaw);
        q.yz=turn(q.yz,-a.pitch);
        if(a.who==0)robot(h,q,a);
        else if(a.who==1) astronaut(h,q,a);
        else animal(h,q,a,a.who==3);
    } else h.x=min(h.x,.69-p.y);
    return h;
}

// Studio lighting. Colour values are sRGB; lighting and edge coverage use linear light.
constant uint palette[]={
    0x221a36,0x243050,0x97b3d9,0xd5e5ff,0xfff7f2,0x1666ed,0x40a8ff,0xd4f5ff,0x0b1632,0x00acd5,0x32ead6,
    0x5a2cb9,0xa776fc,0x56274e,0xff906a,0xffaf1d,0xffd555,0xff7821,0xf34c18,0xffe6bc,0x086878,
    0x00b6ae,0xff81b7,0xffb121,0x1f1428,0xffffff,0xff7964,0x79efff,0x85fff2,0xffe261,0x131441
};
float3 rgb(uint v){return float3(v>>16,(v>>8)&255,v&255)/255.;}
float lightCone(float3 v,float3 dir,float power){return powr(max(.0001,dot(v,normalize(dir))),power);}
float3 surface(float3 p,float3 view,int mat,thread const Pose &a) {
    float2 e=float2(.003,-.003);
    float3 n=normalize(e.xyy*scene(p+e.xyy,a).x+e.yyx*scene(p+e.yyx,a).x+
                       e.yxy*scene(p+e.yxy,a).x+e.xxx*scene(p+e.xxx,a).x);
    float3 key=normalize(float3(-.58,.93,.58));
    float ao=0, len=.043;
    for(int i=0;i<4;i++) {
        ao+=saturate((len-scene(p+n*len,a).x)/len);
        len*=2.22;
    }
    ao=exp(-ao*.52);
    float sh=1., ray=.049;
    for (int i=0;i<14;i++) {
        float d=scene(p+n*.017+key*ray,a).x;
        sh=min(sh,1.85*d/ray);
        ray+=.03+.205*ray;
    }
    sh=smoothstep(-.3,.94,sh);
    float3 base=rgb(palette[mat]);
    float3 ambient=mix(float3(.51,.352,.385),float3(.58,.70,.93),n.y*.5+.5);
    float3 light=ambient*.757*ao+float3(1.04,.93,.81)*sh*saturate(.09+.91*dot(n,key));
    light+=float3(.30,.19,.205)*max(0.0,dot(n,normalize(float3(.66,-.38,.4))))*ao;
    float3 col=base*base*light;
    float3 r=reflect(-view,n);
    float fres=powr(saturate(1.-dot(view,n)),2.5);
    bool visor=mat==Glass||mat==GlassSpace;
    bool eye=mat==Pupil||mat==Amber;
    if(visor || eye) {
        // A broad skylight and two soft boxes in the visor.
        col+=float3(.063,.111,.214)*smoothstep(.21,1.,r.y)*ao;
        col+=float3(.13,.165,.28)*lightCone(r,float3(-.33,.91,.21),9.);
        col+=float3(.29,.49,.95)*lightCone(r,float3(.86,.31,-.42),18.);
        col+=float3(.7,.85,1.)*lightCone(r,float3(-.65,.56,.50),86.);
        if(mat==GlassSpace) {
            col+=float3(.112,.018,.18)*smoothstep(.0,1.,-r.y)*.75;
            col+=float3(.038,.008,.105)*saturate(r.x);
        }
        if(visor) {
            col+=float3(.17,.42,.69)*fres;
            col+=float3(.32,.54,.69)*lightCone(r,float3(-.45,.44,.78),82.);
            col+=float3(.018,.082,.182)*lightCone(r,float3(.25,-.58,.85),10.);
        }
    } else {
        float gloss=mat==Sky || mat==Mint || mat==Pearl || mat==Ocean || mat==Silver || mat==Honey ? 1.0:.28;
        col+=(.022+.096*gloss)*lightCone(r,key,8.+17.*gloss)*sh;
        col+=.50*gloss*lightCone(r,normalize(float3(-.62,.83,.26)),65.)*sh;
        col+=float3(.37,.62,1.)*lightCone(r,float3(.83,.71,-.42),12.)*ao*(.475+.42*gloss);
        col+=float3(.17,.22,.46)*fres*ao*(.35+.43*gloss);
        col+=base*float3(.48,.31,.19)*lightCone(n,float3(.83,.44,-.47),6.)*ao;
    }
    if(mat==CyanLED||mat==MintLED||mat==YellowLED||mat==Shine)col=base*base*1.07+.07;
    if(mat==Blush)col+=.23*base*base;
    if(mat==Pearl||mat==Ice||mat==Chalk)col=col/(1.+.24*col);
    return sqrt(clamp(col,0.,1.));
}
float spark(float2 p,float r) {
    p=abs(p);
    return (powr(p.x,.62)+powr(p.y,.62)-powr(r,.62))*.40;
}
float seg(float2 p,float2 v,float2 w) {
    float2 d=w-v;
    return length((p-v)-d*saturate(dot(p-v,d)/dot(d,d)));
}
float4 marker(float2 p,thread const Pose &a) {
    // Leave the top-right task count visible. The whale has space above its tail.
    float2 q=p-float2(a.who==Whale ? -1.173:1.197,-1.022+.048*a.beat);
    if(a.action==Calling) {
        q=turn(q,-.158);
        float d=length(q);
        float r=.249+.012*a.wag;
        if(d<r) {
            float3 orange=mix(float3(1,.36,.06),float3(1.,.83,.2),.5-q.y*1.8);
            float bang=min(seg(q,float2(0,-.125),float2(0,.028))-.039,length(q-float2(0,.123))-.037);
            if(bang<0)return float4(.176,.092,.167,1.);
            return float4(d<r-.021?orange:float3(1.,.95,.87),1.);
        }
    } else if(a.action==Sleep) {
        for(int j=0;j<2;j++){
            float2 z=q+float2(.105,-.308)-float2(.223,-.285)*float(j);
            z=turn(z,.17)/(1.+.22*j);
            float d=min(length(float2(max(abs(z.x)-.068,0.),abs(z.y)-.087)),seg(z,float2(-.065,.087),float2(.065,-.087)));
            if(d<.043)return float4(d<.026?float3(.99,1.,1.):float3(.34,.365,.676),1.);
        }
    } else if(a.action==Cheer) {
        if(a.who!=Whale)q.x=abs(p.x)-1.188;
        float d=min(spark(q,.151+.05*a.wag),spark(q.yx+float2(-.34,-.116),.087-.036*a.wag));
        if(d<0)return float4(1.,.74,.097,1.);
    }
    return 0;
}
float4 sampleToy(float2 pos,thread const Pose &a){
    float4 mark=marker(pos,a);
    if(mark.w>0.)return mark;
    float3 dir=normalize(float3(.0,-.172,-1.0));
    float3 origin=float3(pos.x,1.407-pos.y*(-dir.z),-pos.y*dir.y)-dir*1.55;
    float travel=0;
    for(int i=0;i<66 && travel<3.04;i++){
        float3 pt=origin+dir*travel;
        Hit h=scene(pt,a);
        if(h.x<.0019)return float4(surface(pt,-dir,int(h.y),a),1.);
        travel+=h.x*.905;
    }
    // Contact shadow, kept translucent for both light and dark workspaces.
    float2 v=(pos-float2(0,1.358))/float2(.68,.09+.16*a.lift);
    float shade=.35*exp(-dot(v,v))/(1.+a.lift*6.);
    return float4(.12,.08,.23,1.)*shade;
}
kernel void renderToy(device uchar4 *buffer [[buffer(0)]],constant Uniforms &u [[buffer(1)]],
                      uint2 xy [[thread_position_in_grid]], uint2 size [[threads_per_grid]]) {
    Pose pose=animate(u);
    float4 color=0;
    for(uint y=0;y<u.samples;y++)for(uint x=0;x<u.samples;x++) {
        float2 uv=(float2(xy)+(float2(x,y)+.5)/float(u.samples))/float2(size)-.5;
        color+=sampleToy(uv*3.13,pose);
    }
    buffer[xy.y*size.x+xy.x]=uchar4(round(color*(255./float(u.samples*u.samples))));
}
