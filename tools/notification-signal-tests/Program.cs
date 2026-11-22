using LaooApi.Services;

var signal=new NotificationSignal();
using var first=signal.Subscribe(1,7,out var a);
using var second=signal.Subscribe(1,7,out var b);
using var otherCompany=signal.Subscribe(2,7,out var c);
using var otherUser=signal.Subscribe(1,8,out var d);
signal.Publish(1,7);
if(!a.IsCompletedSuccessfully || !b.IsCompletedSuccessfully || c.IsCompleted || d.IsCompleted)
    throw new Exception("Notification wakeup crossed user or company scope");
using var disposed=signal.Subscribe(1,9,out var e);
disposed.Dispose();
signal.Publish(1,9);
if(e.IsCompleted) throw new Exception("Disposed listener was notified");
signal.Publish(2,7);
if(!c.IsCompletedSuccessfully || d.IsCompleted) throw new Exception("Wrong listener notified");
Console.WriteLine("Notification signal scope and cleanup passed.");
