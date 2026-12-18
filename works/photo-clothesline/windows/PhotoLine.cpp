// 桌面晾衣绳 · Windows x64 体验版。所有相片在本机处理。
#define UNICODE
#define _UNICODE
#define NOMINMAX
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0601
#endif
#include <windows.h>
#include <windowsx.h>
#include <commdlg.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <gdiplus.h>
#include <memory>
#include <string>
#include <cstdint>
#include "Line.hpp"

using namespace Gdiplus;
using std::wstring;
using Bytes=std::vector<BYTE>;
using Picture=std::shared_ptr<Bitmap>;
const wchar_t title[]=L"桌面晾衣绳 · 怪东西研究所";
const wchar_t className[]=L"OddThingsLab.PhotoLine.1";
const DWORD maxJPEG=2*1024*1024;
struct Card { int art=-1; Picture pic; std::shared_ptr<Bytes> jpeg; };
using Album=line::Album<Card>;
using Stream=std::unique_ptr<IStream,void(*)(IStream*)>;
void releaseStream(IStream* s){if(s)s->Release();}
const CLSID encoder={0x557cf401,0x1a04,0x11d3,{0x9a,0x73,0,0,0xf8,0x1e,0xf3,0x2e}};

// Render into a new bitmap before closing the original file or stream.
Picture square(Bitmap& src,bool imported){
    UINT w=src.GetWidth(),h=src.GetHeight();
    if(!w||!h||uint64_t(w)*h>120000000)return {};
    if(imported){
        UINT bytes=src.GetPropertyItemSize(PropertyTagOrientation);
        if(bytes>=sizeof(PropertyItem)&&bytes<4096){
            Bytes memory(bytes);
            auto info=reinterpret_cast<PropertyItem*>(memory.data());
            if(src.GetPropertyItem(PropertyTagOrientation,bytes,info)==Ok&&info->length==2&&info->value){
                UINT value=*static_cast<WORD*>(info->value);
                const RotateFlipType modes[]={RotateNoneFlipNone,RotateNoneFlipX,Rotate180FlipNone,
                    Rotate180FlipX,Rotate90FlipX,Rotate90FlipNone,Rotate270FlipX,Rotate270FlipNone};
                if(value>1&&value<=8)src.RotateFlip(modes[value-1]);
                w=src.GetWidth();h=src.GetHeight();
            }
        }
    }
    int side=int(std::min(w,h)),size=std::min(640,side);
    Picture out(new Bitmap(size,size,PixelFormat32bppPARGB));
    if(!size||out->GetLastStatus()!=Ok)return {};
    Graphics g(out.get());
    g.Clear(Color(255,255,252,243));
    g.SetInterpolationMode(InterpolationModeHighQualityBicubic);
    if(g.DrawImage(&src,Rect(0,0,size,size),(int(w)-side)/2,(int(h)-side)/2,side,side,UnitPixel)!=Ok)return {};
    return out;
}
Picture decode(const BYTE* bytes,UINT n){
    Stream stream(SHCreateMemStream(bytes,n),releaseStream);
    if(!stream)return {};
    Bitmap src(stream.get());
    if(src.GetLastStatus()!=Ok)return {};
    return square(src,false);
}
Card sample(int index){
    int i=index%12;
    HRSRC r=FindResourceW(nullptr,MAKEINTRESOURCEW(101+i),RT_RCDATA);
    if(!r)return {};
    auto bytes=static_cast<const BYTE*>(LockResource(LoadResource(nullptr,r)));
    return {i,bytes?decode(bytes,SizeofResource(nullptr,r)):Picture{},nullptr};
}
Card readPhoto(const wstring& path){
    Bitmap src(path.c_str());
    if(src.GetLastStatus()!=Ok)return {};
    auto pic=square(src,true);if(!pic)return {};
    IStream* p=nullptr;
    if(FAILED(CreateStreamOnHGlobal(nullptr,TRUE,&p)))return {};
    Stream stream(p,releaseStream);
    if(pic->Save(p,&encoder,nullptr)!=Ok)return {};
    STATSTG info{};LARGE_INTEGER zero{};
    if(FAILED(p->Stat(&info,STATFLAG_NONAME))||!info.cbSize.QuadPart||info.cbSize.QuadPart>maxJPEG||
       FAILED(p->Seek(zero,STREAM_SEEK_SET,nullptr)))return {};
    ULONG n=info.cbSize.LowPart,got=0;
    auto data=std::make_shared<Bytes>(n);
    if(FAILED(p->Read(data->data(),n,&got))||got!=n)return {};
    return {-1,pic,data};
}
wstring albumPath(){
    wchar_t dir[MAX_PATH]{};
    if(FAILED(SHGetFolderPathW(nullptr,CSIDL_LOCAL_APPDATA|CSIDL_FLAG_CREATE,nullptr,0,dir)))return {};
    wstring path=wstring(dir)+L"\\OddThingsLab\\PhotoLine";
    int result=SHCreateDirectoryExW(nullptr,path.c_str(),nullptr);
    if(result!=ERROR_SUCCESS&&result!=ERROR_ALREADY_EXISTS&&result!=ERROR_FILE_EXISTS)return {};
    return path+L"\\album-v1.bin";
}
constexpr DWORD magic=0x314c504f;
struct Header{DWORD tag,count,first,width,paper;};
bool save(const wstring& path,const Album& album,int width,int paper){
    if(path.empty())return false;
    wstring tmp=path+L".tmp";
    HANDLE file=CreateFileW(tmp.c_str(),GENERIC_WRITE,0,nullptr,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);
    if(file==INVALID_HANDLE_VALUE)return false;
    auto write=[&](const void* bytes,DWORD n){
        DWORD written=0;return WriteFile(file,bytes,n,&written,nullptr)&&written==n;
    };
    Header head{magic,DWORD(album.photos.size()),DWORD(album.focus),DWORD(width),DWORD(paper)};
    bool ok=write(&head,sizeof head);
    for(const auto& card:album.photos){
        DWORD n=card.jpeg?DWORD(card.jpeg->size()):0;
        DWORD art=card.jpeg?0:DWORD(card.art+1);
        ok=ok&&write(&art,4)&&write(&n,4)&&(!n||write(card.jpeg->data(),n));
    }
    ok=ok&&FlushFileBuffers(file);
    CloseHandle(file);
    if(ok&&MoveFileExW(tmp.c_str(),path.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH))return true;
    DeleteFileW(tmp.c_str());return false;
}
bool restore(const wstring& path,Album& album,int& width,int& paper){
    if(path.empty())return false;
    HANDLE file=CreateFileW(path.c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);
    if(file==INVALID_HANDLE_VALUE)return false;
    auto read=[&](void* dst,DWORD n){DWORD got=0;return ReadFile(file,dst,n,&got,nullptr)&&got==n;};
    Album local;Header head{};
    bool ok=read(&head,sizeof head)&&head.tag==magic&&head.count&&head.count<=line::maxCards&&
        head.first<head.count&&head.width>=100&&head.width<=65535&&head.paper>=32&&head.paper<=240;
    for(DWORD i=0;ok&&i<head.count;i++){
        DWORD art=0,n=0;ok=read(&art,4)&&read(&n,4)&&n<=maxJPEG;
        if(!ok)break;
        Card c;
        if(n>=4&&art==0){
            auto bytes=std::make_shared<Bytes>(n);
            if(read(bytes->data(),n)&&(*bytes)[0]==255&&(*bytes)[1]==216)
                c={-1,decode(bytes->data(),n),bytes};
        }else if(n==0&&art>=1&&art<=12)c=sample(int(art)-1);
        ok=bool(c.pic);
        if(ok)local.photos.push_back(std::move(c));
    }
    BYTE end=0;DWORD extra=0;
    ok=ok&&ReadFile(file,&end,1,&extra,nullptr)&&!extra;
    CloseHandle(file);
    if(!ok)return false;
    local.focus=int(head.first);
    album=std::move(local);width=int(head.width);paper=int(head.paper);return true;
}

std::vector<wstring> pick(HWND win,bool multiple){
    std::vector<wchar_t> buffer(65536);
    OPENFILENAMEW o{};o.lStructSize=sizeof o;o.hwndOwner=win;
    o.lpstrFilter=L"照片 (*.jpg;*.jpeg;*.png;*.bmp)\0*.jpg;*.jpeg;*.png;*.bmp\0\0";
    o.lpstrFile=buffer.data();o.nMaxFile=DWORD(buffer.size());
    o.Flags=OFN_EXPLORER|OFN_FILEMUSTEXIST|OFN_NOCHANGEDIR|OFN_HIDEREADONLY|OFN_DONTADDTORECENT;
    if(multiple)o.Flags|=OFN_ALLOWMULTISELECT;
    if(!GetOpenFileNameW(&o))return {};
    wstring first=buffer.data();
    const wchar_t* s=buffer.data()+first.size()+1;
    if(!multiple||!*s)return {first};
    std::vector<wstring> files;
    while(*s){files.push_back(first+L"\\"+s);s+=wcslen(s)+1;}
    return files;
}

enum class Drag {none,left,right,slide,card};
enum Command { replaceOne=1,replaceAll,append,removeOne,movePrev,moveNext,undo,one,two,expand,
               previous,next,wind,topmost,reset,help,quit,retry };
struct Toy {
    HWND win=nullptr;
    Album album,backup;
    line::View view{};
    std::vector<line::Swing> poses;
    wstring path=albumPath();
    int x=0,y=0,w=835,h=260,paper=125;
    int held=-1,startX=0,startY=0,startW=0,startSize=0;
    double scale=1,dx=0,dy=0;
    bool top=true,changed=false,failed=false,guarded=false,adjustSize=false;
    RECT area{};POINT origin{};
    Drag drag=Drag::none;
    ULONGLONG last=0,stopAt=0;

    int px(double d)const{return int(std::lround(d*scale));}
    int widthLimit()const{return std::max(111,int((area.right-area.left)/scale));}
    void readArea(){
        SystemParametersInfoW(SPI_GETWORKAREA,0,&area,0);
        if(area.right<=area.left||area.bottom<=area.top)
            area=RECT{0,0,GetSystemMetrics(SM_CXSCREEN),GetSystemMetrics(SM_CYSCREEN)};
        HDC dc=GetDC(nullptr);scale=std::clamp(GetDeviceCaps(dc,LOGPIXELSX)/96.,1.,4.);ReleaseDC(nullptr,dc);
    }
    void demo(){
        album={};backup={};
        for(int i=0;i<12;++i)album.photos.push_back(sample(i));
    }
    void begin(){
        readArea();
        if(!restore(path,album,w,paper)){
            guarded=!path.empty()&&GetFileAttributesW(path.c_str())!=INVALID_FILE_ATTRIBUTES;
            demo();
        }
        x=int(area.left)+(int(area.right-area.left)-px(w))/2;y=int(area.top)+px(10);
        layout();windUp();
    }
    void layout(){
        w=std::clamp(w,110,widthLimit());
        int available=std::max(110,int((area.bottom-area.top)/scale));
        album.focus=std::clamp(album.focus,0,std::max(0,int(album.photos.size())-1));
        view=album.view(w,paper,available);
        h=std::min(available,int(ceil(49+1.98*view.paper)));
        poses.assign(view.n,{});
        for(int i=0;i<view.n;++i)poses[i].a=line::lean(view.first+i);
        draw();
    }
    void place(){
        x=std::clamp(x,int(area.left),std::max(int(area.left),int(area.right)-px(w)));
        y=std::clamp(y,int(area.top),std::max(int(area.top),int(area.bottom)-px(h)));
    }
    void saveNow(){
        if(guarded||!changed)return;
        if(save(path,album,w,paper)){changed=failed=false;return;}
        if(!failed)MessageBoxW(win,L"未能保存这次调整。右键点「重试保存」，退出后可能恢复成上次的排列。",title,MB_OK|MB_ICONWARNING);
        failed=true;
    }
    void schedule(){
        changed=true;SetTimer(win,2,440,nullptr);
    }
    void play(double seconds){
        last=GetTickCount64();stopAt=last+ULONGLONG(1000*seconds);SetTimer(win,1,16,nullptr);
    }
    void windUp(){
        for(int i=0;i<view.n;++i){poses[i].delay=.025+i*std::min(.084,.8/view.n);poses[i].impulse=2.9+(i%5)*.28;}
        play(5.8);
    }
    void tick(){
        if(drag!=Drag::card&&drag!=Drag::none)return;
        ULONGLONG now=GetTickCount64();
        if(held<0&&now>=stopAt){
            KillTimer(win,1);layout();return;
        }
        double time=std::min((now-last)*.001,.055);last=now;
        int steps=std::max(1,int(ceil(time*150)));
        for(int j=0;j<steps;j++)line::step(poses,view,time/steps,held,dx,dy);
        draw();
    }
    void drawCard(Graphics& g,int i){
        int index=view.absolute(i);
        auto state=g.Save();
        g.TranslateTransform(float(view.x(i,w)),float(view.y(i,w)+poses[i].y));
        g.RotateTransform(float(poses[i].a*57.2957795));
        g.ScaleTransform(float(view.paper/200),float(view.paper/200));
        auto box=[&](Color color,int a,int b,int width,int height){
            SolidBrush fill(color);g.FillRectangle(&fill,a,b,width,height);
        };
        for(int r=6;r>=0;r-=2)box(Color(15,15,40,45),-97-r,-1-r,200+r*2,238+r*2);
        box(Color(255,252,243),-100,-9,200,238);
        box(Color(205,198,177),-99,227,198,2);
        auto& img=album.photos[index].pic;
        if(img)g.DrawImage(img.get(),-90,2,180,180);
        Pen stamp((index%2)?Color(30,113,104):Color(200,85,50),2.f);
        for(int j:{201,207}){
            g.DrawBezier(&stamp,-15,j,-10,j-6,-4,j+6,0,j);
            g.DrawBezier(&stamp,0,j,5,j-6,10,j+6,15,j);
        }
        g.RotateTransform(float(-line::lean(index)*28.65));
        box(Color(84,51,26,23),-4,-27,15,54);
        box(Color(125,67,34),-6,-30,13,54);
        box(Color(226,157,81),-7,-31,12,53);
        box(Color(251,215,148),-6,-30,2,50);
        box(Color(108,87,65),-8,-9,14,6);box(Color(226,220,198),-8,-8,14,2);
        g.Restore(state);
    }
    void paint(Graphics& g){
        g.Clear(Color(0,0,0,0));
        g.ScaleTransform(float(scale),float(scale));
        g.SetSmoothingMode(SmoothingModeAntiAlias);g.SetInterpolationMode(InterpolationModeBilinear);
        std::vector<PointF> knots{{20,40}};
        for(int i=0;i<view.n;i++)knots.emplace_back(float(view.x(i,w)),float(view.y(i,w)+poses[i].y));
        knots.emplace_back(float(w-20),40.f);
        Pen shadow(Color(100,60,38,20),5.f),cord(Color(100,67,40),3.3f),thread(Color(234,183,114),1.8f);
        for(auto pen:{&shadow,&cord,&thread})g.DrawCurve(pen,knots.data(),int(knots.size()));
        for(int a:{20,w-20}){
            SolidBrush dark(Color(117,48,41)),red(Color(237,103,70)),light(Color(255,217,165));
            g.FillEllipse(&dark,a-9,33,18,18);g.FillEllipse(&red,a-9,31,18,18);g.FillEllipse(&light,a-5,35,6,5);
        }
        for(int i=0;i<view.n;++i)if(i!=held)drawCard(g,i);
        if(held>=0&&held<view.n)drawCard(g,held);
    }
    void draw(){
        place();
        HDC screen=GetDC(nullptr),mem=CreateCompatibleDC(screen);
        int width=px(w),height=px(h);
        BITMAPINFO bi{};auto& info=bi.bmiHeader;
        info.biSize=sizeof info;info.biWidth=width;info.biHeight=-height;
        info.biPlanes=1;info.biBitCount=32;info.biCompression=BI_RGB;
        void* bits=nullptr;
        HBITMAP dib=CreateDIBSection(screen,&bi,DIB_RGB_COLORS,&bits,nullptr,0);
        if(bits&&mem){
            auto old=SelectObject(mem,dib);
            {
                Bitmap frame(width,height,width*4,PixelFormat32bppPARGB,static_cast<BYTE*>(bits));
                Graphics g(&frame);paint(g);g.Flush(FlushIntentionSync);
            }
            POINT dst{x,y},src{};SIZE size{width,height};
            BLENDFUNCTION alpha{AC_SRC_OVER,0,255,AC_SRC_ALPHA};
            UpdateLayeredWindow(win,screen,&dst,&size,mem,&src,0,&alpha,ULW_ALPHA);
            SelectObject(mem,old);
        }
        if(dib)DeleteObject(dib);
        if(mem)DeleteDC(mem);
        ReleaseDC(nullptr,screen);
    }
    int pin(double a,double b)const{
        if(fabs(b-40)>16)return 0;
        return fabs(a-20)<16?-1:fabs(a-w+20)<16?1:0;
    }
    int hit(double a,double b)const{
        for(int i=view.n-1;i>=0;--i){
            double cx=a-view.x(i,w),cy=b-view.y(i,w)-poses[i].y;
            double s=sin(poses[i].a),c=cos(poses[i].a);
            double X=(cx*c+cy*s)/view.paper,Y=(cy*c-cx*s)/view.paper;
            if(fabs(X)<.51&&Y>-.16&&Y<1.16)return i;
        }
        return -1;
    }
    void down(double a,double b){
        int knot=pin(a,b);held=-1;dx=dy=0;
        GetCursorPos(&origin);startX=x;startY=y;startW=w;startSize=paper;
        adjustSize=GetKeyState(VK_SHIFT)<0;
        if(GetKeyState(VK_MENU)<0)drag=Drag::slide;
        else if(knot)drag=knot<0?Drag::left:Drag::right;
        else if((held=hit(a,b))>=0){drag=Drag::card;play(5);}
        else drag=Drag::slide;
        SetCapture(win);
    }
    void move(){
        if(drag==Drag::none)return;
        POINT p{};GetCursorPos(&p);
        dx=(p.x-origin.x)/scale;dy=(p.y-origin.y)/scale;
        if(drag==Drag::card)return;
        if(drag==Drag::slide){
            x=startX+p.x-origin.x;y=startY+p.y-origin.y;place();
            SetWindowPos(win,nullptr,x,y,0,0,SWP_NOSIZE|SWP_NOZORDER|SWP_NOACTIVATE);return;
        }
        bool left=drag==Drag::left;int delta=int(std::round(left?-dx:dx));
        int limit=int((left?startX+px(startW)-area.left:area.right-startX)/scale);
        int n=line::slots(startW,startSize);
        if(adjustSize){
            paper=std::clamp(startSize+int(delta/(1.22*n)),32,240);
            w=line::widthFor(n,paper);
        }else w=startW+delta;
        w=std::clamp(w,110,std::max(110,limit));
        x=left?startX+px(startW)-px(w):startX;
        layout();
    }
    void up(){
        Drag type=drag;if(type==Drag::none)return;
        drag=Drag::none;
        if(held>=0&&held<view.n&&fabs(dx)<3&&fabs(dy)<3)poses[held].speed+=1.6;
        held=-1;
        if(GetCapture()==win)ReleaseCapture();
        if(type==Drag::card)play(5.4);
        if(type==Drag::left||type==Drag::right)schedule();
    }

    void showCount(int count){
        int old=w;
        if(count>2)paper=std::max(32,std::min(paper,int((widthLimit()-50)/(1.22*count))));
        w=std::clamp(line::widthFor(count,paper),110,widthLimit());x+=px((old-w)/2.);
        if(count>2)album.focus=0;
        if(count==1||count==2)album.focus=view.first;
        layout();schedule();
    }
    void add(std::vector<wstring> files,int cmd,int index=-1){
        if(files.empty())return;
        bool single=cmd==replaceOne&&index>=0&&index<int(album.photos.size());
        int capacity=single?1:cmd==append?line::maxCards-int(album.photos.size()):line::maxCards;
        std::vector<Card> good;
        SetCursor(LoadCursorW(nullptr,IDC_WAIT));
        for(auto& file:files){
            if(int(good.size())>=capacity)break;
            Card c=readPhoto(file);
            if(c.pic)good.push_back(std::move(c));
        }
        SetCursor(LoadCursorW(nullptr,IDC_ARROW));
        if(!good.empty()){
            backup=album;
            if(single)album.photos[index]=good.front();
            else if(cmd==append){
                album.focus=int(album.photos.size());
                album.photos.insert(album.photos.end(),good.begin(),good.end());
            }else{album.photos=good;album.focus=0;}
            layout();schedule();windUp();
        }
        if(good.size()!=files.size())MessageBoxW(win,L"部分照片未挂上。最多可放 48 张，请使用可读取的 JPG、PNG 或 BMP 图片。",title,MB_OK|MB_ICONINFORMATION);
    }
    void menu(POINT p){
        int index=view.absolute(hit((p.x-x)/scale,(p.y-y)/scale));
        int count=int(album.photos.size());
        HMENU m=CreatePopupMenu();
        auto item=[&](int id,const wchar_t* name,bool enabled=true){
            AppendMenuW(m,MF_STRING|(enabled?0:MF_GRAYED),id,name);
        };
        auto sep=[&](){AppendMenuW(m,MF_SEPARATOR,0,nullptr);};
        if(guarded)item(0,L"旧记录无法读取，暂不覆盖。恢复示例后可保存",false);
        if(failed)item(retry,L"照片未保存，点此重试");
        if(index>=0)item(replaceOne,L"换这一张…");
        item(replaceAll,L"换整组照片…");
        item(append,L"再加照片…",count<line::maxCards);
        if(index>=0){
            item(movePrev,L"往前移一张",index>0);item(moveNext,L"往后移一张",index<count-1);
            item(removeOne,L"取下这一张",count>1);
        }
        item(undo,L"撤销上次照片调整",!backup.photos.empty());
        sep();
        item(one,L"只看 1 张");item(two,L"只看 2 张",count>=2);item(expand,L"尽量展开整排");
        item(previous,L"上一张",view.n<count);item(next,L"下一张",view.n<count);
        sep();item(wind,L"吹阵风");item(topmost,L"始终置顶");
        if(top)CheckMenuItem(m,topmost,MF_BYCOMMAND|MF_CHECKED);
        item(help,L"怎么玩？");item(reset,L"恢复示例并清除照片记录…");sep();item(quit,L"退出桌面晾衣绳");
        SetForegroundWindow(win);
        int cmd=TrackPopupMenu(m,TPM_RETURNCMD|TPM_NONOTIFY|TPM_RIGHTBUTTON,p.x,p.y,0,win,nullptr);
        DestroyMenu(m);PostMessageW(win,WM_NULL,0,0);
        switch(cmd){
            case quit:SendMessageW(win,WM_CLOSE,0,0);return;
            case replaceOne:case replaceAll:case append:add(pick(win,cmd!=replaceOne),cmd,index);return;
            case one:case two:showCount(cmd==one?1:2);return;
            case expand:showCount(count);return;
            case wind:windUp();return;
            case previous:case next:album.browse(view,cmd==previous?-1:1);break;
            case undo:if(backup.photos.empty())return;album=std::move(backup);backup={};break;
            case movePrev:case moveNext:{
                backup=album;int to=index+(cmd==movePrev?-1:1);
                if(!album.move(index,to))return;
                album.focus=std::clamp(view.first,std::max(0,to-view.n+1),to);
                break;
            }
            case removeOne:
                if(index<0||count<=1)return;
                backup=album;album.photos.erase(album.photos.begin()+index);break;
            case topmost:
                top=!top;
                SetWindowPos(win,top?HWND_TOPMOST:HWND_NOTOPMOST,0,0,0,0,SWP_NOMOVE|SWP_NOSIZE|SWP_NOACTIVATE);
                return;
            case retry:failed=false;saveNow();return;
            case reset:{
                if(MessageBoxW(win,L"清除本机保存的缩略图和排列，恢复示例图？原照片会保留。",title,
                    MB_OKCANCEL|MB_DEFBUTTON2|MB_ICONQUESTION)!=IDOK)return;
                KillTimer(win,2);
                auto erase=[](const wstring& file){return DeleteFileW(file.c_str())||GetLastError()==ERROR_FILE_NOT_FOUND;};
                if(!path.empty()&&(!erase(path+L".tmp")||!erase(path))){
                    MessageBoxW(win,L"清除记录失败，请检查本机文件权限。",title,MB_OK|MB_ICONWARNING);return;
                }
                guarded=changed=failed=false;demo();paper=125;w=835;layout();windUp();return;
            }
            case help:
                MessageBoxW(win,L"双击相片可以替换它。右键可一次换整组照片。拖动相纸再松手，看看旁边的反应。"
                L"\n\n拖红钉调长度，按住 Shift 拖红钉调相纸大小，按住 Alt 拖动整排。收短后，右键可以翻到下一张。"
                L"\n\n照片缩略图和顺序只留在本机。右键选「退出桌面晾衣绳」关闭。",title,MB_OK|MB_ICONINFORMATION);return;
            default:return;
        }
        layout();schedule();
    }
};

LRESULT CALLBACK proc(HWND hwnd,UINT msg,WPARAM wp,LPARAM lp){
    auto* t=reinterpret_cast<Toy*>(GetWindowLongPtrW(hwnd,GWLP_USERDATA));
    if(msg==WM_NCCREATE){
        t=static_cast<Toy*>(reinterpret_cast<CREATESTRUCTW*>(lp)->lpCreateParams);
        t->win=hwnd;SetWindowLongPtrW(hwnd,GWLP_USERDATA,reinterpret_cast<LONG_PTR>(t));
    }
    if(!t)return DefWindowProcW(hwnd,msg,wp,lp);
    auto a=GET_X_LPARAM(lp)/t->scale,b=GET_Y_LPARAM(lp)/t->scale;
    switch(msg){
        case WM_TIMER:
            if(wp==1)t->tick();
            if(wp==2){KillTimer(hwnd,2);t->saveNow();}
            return 0;
        case WM_LBUTTONDOWN:t->down(a,b);return 0;
        case WM_MOUSEMOVE:t->move();return 0;
        case WM_LBUTTONUP:case WM_CAPTURECHANGED:case WM_CANCELMODE:t->up();return 0;
        case WM_LBUTTONDBLCLK:{
            int i=t->view.absolute(t->hit(a,b));
            if(i>=0&&!t->pin(a,b))t->add(pick(hwnd,false),replaceOne,i);
            return 0;
        }
        case WM_SETCURSOR:{
            POINT p{};GetCursorPos(&p);ScreenToClient(hwnd,&p);
            SetCursor(LoadCursorW(nullptr,t->pin(p.x/t->scale,p.y/t->scale)?IDC_SIZEWE:IDC_HAND));
            return TRUE;
        }
        case WM_RBUTTONUP:{POINT p{};GetCursorPos(&p);t->up();t->menu(p);return 0;}
        case WM_DROPFILES:{
            auto drop=reinterpret_cast<HDROP>(wp);
            UINT n=DragQueryFileW(drop,0xffffffff,nullptr,0);
            std::vector<wstring> files;POINT p{};DragQueryPoint(drop,&p);
            for(UINT i=0;i<std::min(n,UINT(line::maxCards+1));++i){
                std::vector<wchar_t> path(DragQueryFileW(drop,i,nullptr,0)+1);
                if(DragQueryFileW(drop,i,path.data(),UINT(path.size())))files.emplace_back(path.data());
            }
            DragFinish(drop);
            int index=t->view.absolute(t->hit(p.x/t->scale,p.y/t->scale));
            bool custom=std::any_of(t->album.photos.begin(),t->album.photos.end(),[](const Card& c){return bool(c.jpeg);});
            t->add(std::move(files),index>=0&&n==1?replaceOne:custom?append:replaceAll,index);return 0;
        }
        case WM_SETTINGCHANGE:case WM_DISPLAYCHANGE:
            if(t->album.photos.empty())break;
            t->up();t->readArea();t->layout();return 0;
        case WM_QUERYENDSESSION:t->saveNow();return TRUE;
        case WM_CLOSE:
            t->saveNow();
            if((t->failed||(t->guarded&&t->changed))&&
                MessageBoxW(hwnd,L"照片调整未保存，确定退出？",title,MB_OKCANCEL|MB_DEFBUTTON2|MB_ICONWARNING)!=IDOK)return 0;
            DestroyWindow(hwnd);return 0;
        case WM_DESTROY:PostQuitMessage(0);return 0;
    }
    return DefWindowProcW(hwnd,msg,wp,lp);
}

int WINAPI WinMain(HINSTANCE instance,HINSTANCE,LPSTR,int){
    HANDLE mutex=CreateMutexW(nullptr,FALSE,L"Local\\OddThingsLab-PhotoLine-v1");
    if(!mutex||GetLastError()==ERROR_ALREADY_EXISTS){
        if(HWND existing=FindWindowW(className,nullptr))SetForegroundWindow(existing);
        if(mutex)CloseHandle(mutex);
        return 0;
    }
    SetProcessDPIAware();
    HRESULT hr=OleInitialize(nullptr);
    GdiplusStartupInput input;ULONG_PTR token=0;
    if(GdiplusStartup(&token,&input,nullptr)!=Ok){if(SUCCEEDED(hr))OleUninitialize();CloseHandle(mutex);return 1;}
    int status=1;
    {
        Toy toy;
        WNDCLASSW wc{};wc.style=CS_DBLCLKS;wc.hInstance=instance;wc.lpszClassName=className;
        wc.lpfnWndProc=proc;wc.hIcon=LoadIconW(instance,MAKEINTRESOURCEW(1));wc.hCursor=LoadCursorW(nullptr,IDC_HAND);
        if(RegisterClassW(&wc)){
            HWND win=CreateWindowExW(WS_EX_LAYERED|WS_EX_TOPMOST|WS_EX_TOOLWINDOW,className,title,
                WS_POPUP,0,0,1,1,nullptr,nullptr,instance,&toy);
            if(win){
                toy.begin();DragAcceptFiles(win,TRUE);ShowWindow(win,SW_SHOWNOACTIVATE);
                MSG message{};
                while(GetMessageW(&message,nullptr,0,0)>0){TranslateMessage(&message);DispatchMessageW(&message);}
                status=0;
            }
            UnregisterClassW(className,instance);
        }
    }
    GdiplusShutdown(token);if(SUCCEEDED(hr))OleUninitialize();CloseHandle(mutex);return status;
}
