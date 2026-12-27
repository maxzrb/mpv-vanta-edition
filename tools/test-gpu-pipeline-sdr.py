"""经典 SDR 路线的实际 RGB10 交换链与独立标准参考。"""
import json,runpy
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
t=runpy.run_path(str(ROOT/'tools/test-gpu-pipeline.py'));OUT=t['OUT']


def main():
    results=[]
    for bits,matrix,full,wide in ((8,6,True,False),(12,1,False,False),(16,9,True,True)):
        name=f'classic-{bits}-{matrix}-{int(full)}'
        media,expected=t['fixtures']['fixture'](name,bits,matrix,full,wide)
        for backend in ('d3d11','vulkan'):
            rows,status=t['capture'](media,name,backend,mode='sdr')
            final=next(r for r in rows if r[0]['phase']=='present')
            assert final[0]['format']==24,final[0]
            actual=[t['pixel'](final,i%4*64+32,i//4*64+32) for i in range(16)]
            error=max(abs(a-b) for rgb,ref in zip(actual,expected) for a,b in zip(rgb,ref))
            # HQ 单帧缓存位于量化前。禁用抖动时不应再出现半精度或 8 位中转误差。
            assert status['actual_settings']['hq-3fp-color'] is True
            assert status['actual_settings']['dither-depth'] in ('no',False)
            budget=.5/1023+.00002
            means=[]
            for i in range(16):
                samples=[t['pixel'](final,x,y) for y in range(i//4*64+8,i//4*64+56) for x in range(i%4*64+8,i%4*64+56)]
                means.append([sum(v[c] for v in samples)/len(samples) for c in range(3)])
            mean_error=max(abs(a-b) for rgb,ref in zip(means,expected) for a,b in zip(rgb,ref))
            results.append(dict(test=name,backend=backend,max_encoded_error=error,final_format=24,
                                max_block_mean_error=mean_error,dither_depth=status['actual_settings']['dither-depth'],mode=status['mode'],
                                reference_passed=max(error,mean_error)<=budget,
                                reference_scope='HQ 色度矩阵和 sRGB 编码，RGB10 半码及浮点运算预算'))
            print('PASS' if results[-1]['reference_passed'] else 'REFERENCE DIFF',name,backend,error,mean_error,flush=True)
    (OUT/'pipeline-classic-results.json').write_text(json.dumps(results,ensure_ascii=False,indent=2)+'\n',encoding='utf-8',newline='\n')
    assert all(row['reference_passed'] for row in results), '经典 SDR 独立参考存在差异'


if __name__=='__main__':main()
