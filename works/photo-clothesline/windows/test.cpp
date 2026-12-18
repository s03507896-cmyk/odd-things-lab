// Compile with a C++17 compiler. No Windows APIs needed.
#include "Line.hpp"
#include <cassert>
#include <iostream>
int main(){
    int cases=0;
    for(int count=1;count<=line::maxCards;count++){
        line::Album<int> album;
        for(int i=0;i<count;i++)album.photos.push_back(i);
        const auto order=album.photos;
        for(int paper:{32,48,79,125,199,240}){
            for(int requested:{1,2,3,6,12,24,48}){
                int width=std::max(110,line::widthFor(requested,paper));
                auto view=album.view(width,paper,570);
                assert(view.n==std::min(requested,count));
                assert(view.paper<=paper&&view.paper>0);
                assert(view.absolute(-1)==-1&&view.absolute(view.n)==-1);
                for(int i=0;i<view.n;i++){
                    assert(view.x(i,width)-.5*view.paper>20);
                    assert(view.x(i,width)+.5*view.paper<width-20);
                    assert(view.y(i,width)>=40);
                    if(i>0)assert(view.x(i,width)>view.x(i-1,width)+view.paper);
                }
                for(int i=0;i<count;i++){
                    int start=view.first;
                    album.browse(view,1);view=album.view(width,paper,570);
                    auto second=view;
                    album.browse(second,-1);
                    assert(album.view(width,paper,570).first==start);
                    album.browse(album.view(width,paper,570),1);
                    view=album.view(width,paper,570);
                    assert(view.first>=0&&view.first+view.n<=count);
                }
                assert(album.photos==order);cases++;
            }
            for(int w:{1920,110,490,110,2048,1392,182,306,860}){
                auto v=album.view(w,paper,700);
                assert(v.n>=1&&v.n<=count&&album.photos==order);
            }
        }
        if(count>1){
            assert(album.move(0,count-1)&&album.photos.back()==0);
            assert(album.move(count-1,0)&&album.photos==order);
        }
        assert(!album.move(-1,0)&&!album.move(0,count)&&album.photos==order);
    }
    line::View view{0,6,125};
    std::vector<line::Swing> poses(6);
    for(int i=0;i<6;i++)poses[i].a=line::lean(i);
    for(int frame=0;frame<150;++frame)line::step(poses,view,1./150,2,120,60);
    assert(poses[2].y>30&&poses[1].y>1&&poses[3].y>1);
    for(int frame=0;frame<1200;++frame)line::step(poses,view,1./150,-1,0,0);
    for(int i=0;i<6;++i){
        assert(std::abs(poses[i].a-line::lean(i))<.002);
        assert(std::abs(poses[i].y)<.005);
    }
    std::cout<<cases<<" layout cases passed, order preserved, swing settled\n";
}
