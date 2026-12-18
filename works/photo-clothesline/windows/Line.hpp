#pragma once
#include <algorithm>
#include <cmath>
#include <vector>
#include <utility>

namespace line {
constexpr int maxCards = 48;
inline int widthFor(int n,int paper){return int(std::ceil(50+n*1.22*paper));}
inline int slots(int w,int paper){
    return std::clamp(int(std::floor((w-50)/(1.22*paper)+.34)),1,maxCards);
}
struct View {
    int first=0,n=0;
    double paper=0;
    int absolute(int i)const{return i<0||i>=n?-1:first+i;}
    double x(int i,int width)const{return width*.5+(i-(n-1)*.5)*(width-50)/n;}
    double y(int i,int width)const{
        double a=(x(i,width)-width*.5)/(width*.5-20);
        return 40+std::min((width-40)*.06,paper*.215)*(1-a*a);
    }
};
template<class Image> struct Album {
    std::vector<Image> photos;
    int focus=0;
    View view(int w,int paper,int availableHeight)const{
        int total=int(photos.size()),n=std::min(slots(w,paper),total);
        if(!n)return {};
        return {std::clamp(focus,0,total-n),n,std::max(4.,std::min({double(paper),(w-50)/(1.22*n),(availableHeight-49)/1.98}))};
    }
    bool move(int a,int b){
        int total=int(photos.size());
        if(a<0||a>=total||b<0||b>=total||a==b)return false;
        Image item=photos[a];
        photos.erase(photos.begin()+a);
        photos.insert(photos.begin()+b,std::move(item));
        return true;
    }
    void browse(const View& v,int dir){
        int last=int(photos.size())-v.n;
        focus=dir<0?(v.first==0?last:v.first-1):(v.first==last?0:v.first+1);
    }
};
struct Swing {double a=0,speed=0,y=0,vy=0,delay=0,impulse=0;};
inline double lean(int i){constexpr double a[]={-.093,.072,-.061,.086,-.044,.056,-.082,.071};return a[i%8];}
inline void step(std::vector<Swing>& poses,View v,double dt,int held,double dx,double dy){
    const int n=int(poses.size());
    for(int i=0;i<n;++i){
        Swing& s=poses[i];
        bool hand=i==held;
        double next=(i?poses[i-1].y:0)+(i+1<n?poses[i+1].y:0);
        double f=hand?(std::clamp(dy,-.29*v.paper,.44*v.paper)-s.y)*500-37*s.vy:
            -138*s.y+58*(next-2*s.y)-7.8*s.vy;
        if(s.delay>0&&(s.delay-=dt)<=0){s.speed+=s.impulse;s.vy+=s.impulse*v.paper*.39;}
        double target=hand?std::clamp(-std::atan2(dx,v.paper*.64),-1.08,1.08):lean(v.first+i);
        s.vy+=f*dt;s.y+=s.vy*dt;
        s.speed+=((target-s.a)*(hand?192:43)-(hand?22:2.15)*s.speed)*dt;
        s.a=std::clamp(s.a+s.speed*dt,-1.3,1.3);
    }
}
}
