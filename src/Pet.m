#include <unistd.h>
#import <AppKit/AppKit.h>
#import <SceneKit/SceneKit.h>
#import <QuartzCore/QuartzCore.h>

static NSPanel *panel;
static SCNNode *body,*head,*eyes[2],*arms[2],*fins[6],*tailNode;
static BOOL pinned,dragging;
static NSPoint target,start,origin;
static double touched=-10,last,velocityX,velocityY;
static int mood;
static NSString *sample,*domain,*browser;
static BOOL busy;
#define V SCNVector3Make
static NSColor *color(int hex){
 return [NSColor colorWithSRGBRed:(hex>>16)/255. green:((hex>>8)&255)/255. blue:(hex&255)/255. alpha:1];
}
static SCNNode *orb(SCNNode *parent,int tint,double x,double y,double z,double w,double h,double d){
 SCNSphere *s=[SCNSphere sphereWithRadius:1];s.segmentCount=36;
 SCNMaterial *m=[SCNMaterial material];m.diffuse.contents=color(tint);
 m.lightingModelName=SCNLightingModelPhysicallyBased;
 m.roughness.contents=@(tint==0x211d48?.16:.55);s.materials=@[m];
 SCNNode *n=[SCNNode nodeWithGeometry:s];n.position=V(x,y,z);n.scale=V(w,h,d);[parent addChildNode:n];return n;
}
static SCNNode *group(SCNNode *parent){
 SCNNode *n=[SCNNode node];[parent addChildNode:n];return n;
}
static void scene(SCNView *view){
 SCNScene *world=[SCNScene scene];view.scene=world;view.backgroundColor=NSColor.clearColor;
 view.antialiasingMode=SCNAntialiasingModeMultisampling4X;
 SCNNode *root=world.rootNode,*cam=group(root);
 cam.camera=[SCNCamera camera];cam.camera.usesOrthographicProjection=YES;
 cam.camera.orthographicScale=4.6;cam.position=V(0,0,9);view.pointOfView=cam;
 for(int i=0;i<3;i++){
 SCNNode *n=group(root);n.light=[SCNLight light];
 n.light.type=i?SCNLightTypeDirectional:SCNLightTypeAmbient;
 n.light.color=color(i==2?0xffb4cd:0xffffff);
 n.light.intensity=i==0?520:i==1?1050:1300;
 n.eulerAngles=V(-.65,i==2?2.3:-.6,0);
 }
 body=group(root);head=group(body);head.position=V(0,.33,0);
 int violet=0x7742ff;
 SCNNode *core=orb(body,0x150f35,0,-.29,0,1.08,1.1,1);
 NSString *warp=@"#pragma body\nfloat h = max(0.0, _geometry.position.y);\n_geometry.position.xz *= (1.0 - 0.58*h);\n_geometry.position.x += h*h*(0.21+0.19*sin(u_time*3.1+h*4.0));\n_geometry.position.y += h*h*(0.75+0.09*sin(u_time*4.0));";
 core.geometry.shaderModifiers=@{SCNShaderModifierEntryPointGeometry:warp};
 core.geometry.firstMaterial.shaderModifiers=@{SCNShaderModifierEntryPointFragment:@"#pragma body\nfloat rim = pow(1.0-abs(dot(normalize(_surface.normal),normalize(_surface.view))),2.0);\n_output.color.rgb += rim*float3(0.34,0.14,0.95);"};
 head.position=V(0,-.32,0);
 for(int i=0;i<2;i++){
 int s=i?1:-1;
 SCNNode *e=eyes[i]=group(head);e.position=V(s*.38,.02,.94);
 SCNNode *iris=orb(e,0xb4fff9,0,0,0,.105,.202,.055);
 iris.geometry.firstMaterial.emission.contents=color(0x83fff8);
 SCNNode *halo=orb(e,0x62eafa,0,0,-.008,.17,.27,.061);halo.opacity=.23;
 halo.geometry.firstMaterial.emission.contents=color(0x53ddff);
 arms[i]=group(body);arms[i].position=V(s*.81,-.61,-.06);
 SCNNode *tongue=orb(arms[i],violet,s*.17,.32,0,.33,.67,.45);
 tongue.opacity=.74;tongue.geometry.shaderModifiers=@{SCNShaderModifierEntryPointGeometry:warp};
 tongue.geometry.firstMaterial.emission.contents=color(0x371495);
 for(int j=0;j<3;j++){
 SCNNode *spark=fins[i*3+j]=orb(body,violet,0,0,0,.05,.09,.05);
 spark.geometry.firstMaterial.emission.contents=color(j==1?0x7afaff:0xc6a4ff);
 }
 }
 tailNode=orb(body,0x6431fe,0,-.25,-.1,1.17,1.19,1.02);
 tailNode.geometry.shaderModifiers=@{SCNShaderModifierEntryPointGeometry:warp};
 tailNode.geometry.firstMaterial.emission.contents=color(0x7133ff);
 tailNode.opacity=.26;

}
@interface PetView:SCNView
@end
@implementation PetView
-(BOOL)acceptsFirstMouse:(NSEvent*)event{return YES;}
-(void)mouseDown:(NSEvent*)event{
 touched=CACurrentMediaTime();start=NSEvent.mouseLocation;origin=panel.frame.origin;dragging=YES;
}
-(void)mouseDragged:(NSEvent*)event{
 NSPoint p=NSEvent.mouseLocation;pinned=YES;
 target=NSMakePoint(origin.x+p.x-start.x,origin.y+p.y-start.y);
 [panel setFrameOrigin:target];
}
-(void)mouseUp:(NSEvent*)event{dragging=NO;if(event.clickCount==2)pinned=NO;}
-(void)rightMouseDown:(NSEvent*)event{[NSApp activateIgnoringOtherApps:YES];for(NSWindow *w in NSApp.windows)if(w!=panel&&w.canBecomeMainWindow){[w makeKeyAndOrderFront:nil];break;}}
@end

static void locate(void){
 if(pinned||dragging)return;
 pid_t pid=NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
 NSArray *list=CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly|kCGWindowListExcludeDesktopElements,kCGNullWindowID));
 for(NSDictionary *w in list){
 if([w[(__bridge id)kCGWindowOwnerPID] intValue]!=pid||[w[(__bridge id)kCGWindowLayer] intValue]!=0)continue;
 CGRect r;
 if(!CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)w[(__bridge id)kCGWindowBounds],&r)||r.size.width<260||r.size.height<180)continue;
 CGFloat top=NSMaxY(NSScreen.screens.firstObject.frame)-r.origin.y;
 NSPoint anchor=NSMakePoint(CGRectGetMaxX(r)-100,top-30);
 for(NSScreen *screen in NSScreen.screens)if(NSPointInRect(anchor,screen.frame)){
 NSRect f=screen.visibleFrame;
 target.x=fmax(NSMinX(f),fmin(NSMaxX(f)-176,anchor.x-88));
 target.y=fmax(NSMinY(f),fmin(NSMaxY(f)-176,top-28));
 return;
 }
 }
}
static void frame(void){
 double t=CACurrentMediaTime(),dt=fmin(.05,t-last);last=t;
 NSPoint p=panel.frame.origin,c=NSEvent.mouseLocation;
 if(!dragging){
 double decay=exp(-14*dt);
 #define STEP(axis,v) {double a=p.axis-target.axis,b=v+14*a;p.axis=target.axis+(a+b*dt)*decay;v=(v-14*b*dt)*decay;}
 STEP(x,velocityX);STEP(y,velocityY);
 if(hypot(p.x-panel.frame.origin.x,p.y-panel.frame.origin.y)>.15)[panel setFrameOrigin:p];
 }
 double dx=c.x-p.x-88,dy=c.y-p.y-88;
 double phase=fmin(1,(t-touched)/.72),jump=4*phase*(1-phase);
 double breath=sin(t*2.35),blink=1-.95*exp(-pow((fmod(t,4.17)-2)*16,2));
 BOOL reduced=NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
 if(reduced){breath=jump=0; t=0;}
 body.position=V(0,.047*breath+.39*jump-.18*(mood<0),0);
 body.scale=V(1-.016*breath,1+.023*breath,1);
 body.eulerAngles=V(0,0,.025*sin(t*2)-.18*tanh(velocityX/700)+.13*sin(phase*2*M_PI)*jump);
 head.eulerAngles=V(-.14*tanh(dy/230)+.13*(mood<0),.18*tanh(dx/250),.06*sin(t*1.7));
 tailNode.opacity=.25+.09*breath+.26*jump;
 for(int i=0;i<2;i++){
 int s=i?1:-1;eyes[i].scale=V(1,blink*(mood<0?.65:1),1);
 arms[i].eulerAngles=V(0,.12*sin(t*2),-s*(.37+.21*sin(t*3+i)+.39*jump));
 for(int j=0;j<3;j++){
 double q=fmod(t*.39+j*.33+i*.13,1);
 SCNNode *spark=fins[i*3+j];
 spark.position=V(s*(1.21+.29*sin(q*5+i)+.46*jump),-.86+2.75*q+.29*jump,.29*sin(q*6));
 spark.opacity=sin(q*M_PI);spark.eulerAngles=V(0,0,s*.4*sin(t*3+j));
 }
 }
}
void launchPet(void){
 NSRect f=NSScreen.mainScreen.visibleFrame;target=NSMakePoint(NSMaxX(f)-190,NSMinY(f)+10);
 panel=[[NSPanel alloc]initWithContentRect:NSMakeRect(target.x,target.y,176,176) styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
 panel.opaque=NO;panel.backgroundColor=NSColor.clearColor;panel.hasShadow=NO;panel.level=NSFloatingWindowLevel;panel.hidesOnDeactivate=NO;
 panel.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorFullScreenAuxiliary;
 PetView *v=[[PetView alloc]initWithFrame:NSMakeRect(0,0,176,176) options:nil];scene(v);panel.contentView=v;[panel orderFrontRegardless];
 [NSTimer scheduledTimerWithTimeInterval:.18 repeats:YES block:^(NSTimer *timer){locate();}];
 [NSRunLoop.mainRunLoop addTimer:[NSTimer timerWithTimeInterval:1./60 repeats:YES block:^(NSTimer *timer){frame();}] forMode:NSRunLoopCommonModes];
}
void setMood(int m){mood=m;}
const char *activity(int sites){
 NSRunningApplication *app=NSWorkspace.sharedWorkspace.frontmostApplication;
 NSString *bid=app.bundleIdentifier?:@"";
 if(!sites||![browser isEqual:bid]){domain=nil;browser=nil;}
 if(app.processIdentifier==getpid()||CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState,kCGAnyInputEventType)>120)return "";
 sample=app.localizedName?:@"";
 BOOL safari=[bid isEqual:@"com.apple.Safari"];
 if(sites&&(safari||[bid isEqual:@"com.google.Chrome"]||[bid isEqual:@"com.microsoft.edgemac"]||[bid isEqual:@"com.brave.Browser"])){
 browser=bid;
 if(domain.length)sample=domain;
 if(!busy){
 busy=YES;
 NSString *source=[NSString stringWithFormat:@"with timeout of 3 seconds\ntell application id \"%@\" to get URL of %@ of front window\nend timeout",bid,safari?@"current tab":@"active tab"];
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
 @autoreleasepool{
 NSTask *task=[NSTask new];task.launchPath=@"/usr/bin/osascript";task.arguments=@[@"-e",source];
 NSPipe *pipe=[NSPipe pipe];task.standardOutput=pipe;task.standardError=NSFileHandle.fileHandleWithNullDevice;
 NSString *host=nil;
 if([task launchAndReturnError:nil]){
 NSString *url=[[NSString alloc]initWithData:pipe.fileHandleForReading.readDataToEndOfFile encoding:NSUTF8StringEncoding];
 NSURL *u=[NSURL URLWithString:[url stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]];
 if([@[@"https",@"http"] containsObject:u.scheme?:@""])host=u.host.lowercaseString;
 }
 dispatch_async(dispatch_get_main_queue(),^{busy=NO;if([browser isEqual:bid])domain=host;});
 }
 });
 }
 }
 return sample.UTF8String;
}
