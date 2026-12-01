# ตรวจสอบแพ็กเกจกราฟสำหรับ Dashboard เบิกค่าเดินทาง

- แพ็กเกจที่ทดลอง: fl_chart 1.3.1, MIT; รองรับ Windows, Web, Android และ iOS
- ตรวจในโปรเจกต์ทดลองแยกจากโปรเจกต์หลัก: flutter pub get สำเร็จ และ flutter pub get --offline สำเร็จหลังเตรียม cache
- ทดลองร่วมกับ vector_math 2.4.2 ซึ่งเป็นรุ่นที่ล็อกไว้ในโปรเจกต์หลักแล้ว และ resolve แบบ offline ได้
- dependencies ในการทดลอง: equatable 3.0.0 (MIT), collection 1.19.1 (BSD), vector_math 2.4.2 (BSD), characters 1.4.1 (BSD), meta 1.19.0 (BSD), material_color_utilities 0.13.0 (Apache 2.0) และ Flutter SDK
- License และ copyright ของแต่ละแพ็กเกจต้องรวมตามข้อกำหนดเมื่อแจกจ่ายแอป
- การทดลองนี้ยังไม่ยืนยันว่า dependency ทั้งหมดในโปรเจกต์หลักจะ resolve โดยไม่เปลี่ยน lockfile อื่น ต้องตรวจในสำเนาที่มี path dependencies ครบก่อนเพิ่มลงโปรเจกต์หลัก
- การ resolve offline ไม่เท่ากับการทดสอบ build หรือ runtime offline ของทุกแพลตฟอร์ม ซึ่งยังต้องตรวจแยก
