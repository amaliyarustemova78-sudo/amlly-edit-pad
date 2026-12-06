## AmllyEdit Pad v0.10.1: Oynatma düzeltmesi

**Düzeltilen hata:** Program monitöründe video oynamıyor, sürekli yükleniyor gibi dönüp duruyordu (v0.8'de ortaya çıkan hata).

**Neden:** Oynatıcının açılması tablette yarım saniyeden uzun sürüyordu. Bu sırada zaman çizelgesinin saati ilerlemeye devam ediyor, sonra da videoyu sürekli öne sardırıyordu. Her sarma videoyu yeniden yüklediği için sonsuz bir döngü oluşuyordu.

**Çözüm:**
- Saat artık videoyu bekliyor. Video yüklenirken oynatma kafası durur, video başlayınca zaman doğrudan videodan okunur.
- Zamanı yöneten oynatıcı hiçbir zaman zorla sarılmıyor. Diğer katmanlar yalnızca belirgin biçimde kayarsa (0,6 saniyeden fazla) hizalanıyor.
- Bozuk bir dosya yüzünden oynatıcı 4 saniyeden uzun yanıt vermezse oynatma takılı kalmadan devam ediyor.
