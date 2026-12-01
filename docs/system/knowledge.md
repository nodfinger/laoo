# Knowledge

> สถานะหลักฐาน ณ 13 พ.ย. 2569: แยกข้อกำหนดที่เขียนไว้แล้วออกจาก Route/โค้ดที่พบจริง; ชื่อ Route ไม่ใช่ข้อกำหนดธุรกิจ

## ขอบเขตและเจ้าของ

- ระบบธุรกิจ: Knowledge
- โฟลเดอร์เจ้าของโค้ดหลัก: `projects/knowledge`
- ProjectCode และเจ้าของข้อมูล: ระบุเฉพาะเมื่อมีหลักฐานใน Route/เอกสาร; ต้องตรวจ migration และ API ก่อนแก้ข้อมูล

## เมนูและพฤติกรรมที่พบในโค้ด

| MenuCode | Route / หน้าที่เห็นจากชื่อ | ScreenType | ProjectCode ใน Route | โค้ด | หลักฐาน |
|---|---|---:|---|---|---|
| `49001` | `/company/knowledge-settings` | 2 | `LAOO_KNOWLEDGE` | true | [`projects/knowledge/lib/features/knowledge/knowledge_route_contract.dart`](../../projects/knowledge/lib/features/knowledge/knowledge_route_contract.dart) |
| `49002` | `/company/knowledge-taxonomy` | 1 | `LAOO_KNOWLEDGE` | true | [`projects/knowledge/lib/features/knowledge/knowledge_route_contract.dart`](../../projects/knowledge/lib/features/knowledge/knowledge_route_contract.dart) |
| `49003` | `/company/knowledge-articles` | 4 | `LAOO_KNOWLEDGE` | true | [`projects/knowledge/lib/features/knowledge/knowledge_route_contract.dart`](../../projects/knowledge/lib/features/knowledge/knowledge_route_contract.dart) |
| `49004` | `/company/knowledge-reviews` | 2 | `LAOO_KNOWLEDGE` | true | [`projects/knowledge/lib/features/knowledge/knowledge_route_contract.dart`](../../projects/knowledge/lib/features/knowledge/knowledge_route_contract.dart) |

| `49005` | `/company/knowledge-library` | 3 | `LAOO_KNOWLEDGE` | true | [`projects/knowledge/lib/features/knowledge/knowledge_route_contract.dart`](../../projects/knowledge/lib/features/knowledge/knowledge_route_contract.dart) |
| `49006` | `/company/knowledge-questions` | 1 | `LAOO_KNOWLEDGE` | true | [`projects/knowledge/lib/features/knowledge/knowledge_route_contract.dart`](../../projects/knowledge/lib/features/knowledge/knowledge_route_contract.dart) |
| `49007` | `/company/my-knowledge` | 3 | `LAOO_KNOWLEDGE` | true | [`projects/knowledge/lib/features/knowledge/knowledge_route_contract.dart`](../../projects/knowledge/lib/features/knowledge/knowledge_route_contract.dart) |
| `49008` | `/company/knowledge-reports` | 3 | `LAOO_KNOWLEDGE` | true | [`projects/knowledge/lib/features/knowledge/knowledge_route_contract.dart`](../../projects/knowledge/lib/features/knowledge/knowledge_route_contract.dart) |

## ข้อกำหนด Function ปัจจุบัน

ยังไม่พบสเปก Function ที่ยืนยันครบทุกเมนูในระบบนี้; ข้อกำหนดที่ย้ายและตรวจได้จะอยู่ในหัวข้อเฉพาะด้านล่าง

## Input / Validation / Flow / สถานะ / Permission / API

สำหรับเมนูที่ไม่มีสเปกเฉพาะ ยังไม่ยืนยันรายละเอียด Input, Validation, Flow, สถานะ, ActionCode, API และตารางข้อมูลจากการมี Route เพียงอย่างเดียว ต้องเปิด Controller, DTO, migration และสิทธิ์ของ MenuCode ก่อนพัฒนา

## ความเชื่อมโยงข้ามระบบและช่องว่าง

ดูแหล่ง Route รายเมนูและ [รายงานช่องว่าง](../reports/FUNCTION_DOC_AUDIT_20261113.md) ก่อนแก้ไขข้ามโมดูล

## สถานะรายละเอียดรายเมนู

| MenuCode | Input / Validation | Flow / สถานะ | Permission | API / DTO |
|---|---|---|---|---|
| `49001` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `49002` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `49003` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `49004` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `49005` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `49006` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `49007` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
| `49008` | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ตรวจข้อกำหนดเฉพาะด้านบนและ Source | ยังต้องตรวจ ActionCode | ยังต้องตรวจ API/DTO |
