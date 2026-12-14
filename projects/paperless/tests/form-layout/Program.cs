using System.Text.Json;
using LaooPaperlessModule;

static JsonElement Layout(int columns, params object[] fields) => JsonSerializer.SerializeToElement(new {
    cards = new[] {new {name="ข้อมูล",rows = new[] {new {columns,fields}}}}
});
static void Check(string scenario, JsonElement schema, bool publish, bool expected)
{
    if(FormLayout.IsValid(schema,publish)!=expected) throw new Exception(scenario);
    Console.WriteLine("PASS "+scenario);
}
var field=new {id="f1",name="วันที่",type="date"};
Check("blank draft",Layout(1),false,true);
Check("empty publication",Layout(1),true,false);
Check("valid form",Layout(2,field),true,true);
Check("duplicate stable field ID",Layout(2,field,field),true,false);
Check("column count",Layout(5),false,false);
Check("row overflow",Layout(1,field,field),false,false);
var nested=new {id="g1",name="รายละเอียด",type="tabs",tabs=new[]{ new {name="ข้อมูล",cards=Layout(1,field).GetProperty("cards")} }};
Check("nested form",Layout(1,nested),true,true);
Check("duplicate across nested form",Layout(2,field,nested),true,false);
Check("blank selection list",Layout(1,new {id="f2",name="เลือก",type="select",options=Array.Empty<string>()}),false,false);

var productSource = new {mode="lookup",dataset="items",column="itemName",showCodeAndName=true};
object Checklist(int rows) => new {id="products",name="สินค้า",type="checklist",visibleRows=rows,source=productSource};
Check("publish product checklist with code and name",Layout(1,Checklist(5)),true,true);
Check("invalid checklist height",Layout(1,Checklist(0)),true,false);