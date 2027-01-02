-- 074: 12 لوناً إضافياً للعقار. يوسّع القيم المقبولة لخانة «لون العقار» فقط. يمكن تشغيله أكثر من مرة
update private.rec_fields set vals = '{navy,brown,olive,pink,indigo,coal,royal,petrol,plum,maroon,slate,sand,brick,forest,sky,mustard,aubergine,choco}' where col = 'props' and path = 'color';
