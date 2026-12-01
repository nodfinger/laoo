namespace LaooApi.Services;

// In-process wakeups supplement the database refresh for multi-instance deployments.
public sealed class NotificationSignal
{
    private readonly object gate = new();
    private readonly Dictionary<(long company,long user),HashSet<TaskCompletionSource<bool>>> waiters = new();

    public IDisposable Subscribe(long company,long user,out Task notification)
    {
        var key=(company,user);
        var source=new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
        lock(gate)
        {
            if(!waiters.TryGetValue(key,out var group)) waiters[key]=group=[];
            group.Add(source);
        }
        notification=source.Task;
        return new Subscription(() => { lock(gate) { if(waiters.TryGetValue(key,out var group)) { group.Remove(source); if(group.Count==0) waiters.Remove(key); } } });
    }

    public void Publish(long company,long user)
    {
        TaskCompletionSource<bool>[] targets;
        lock(gate)
        {
            if(!waiters.Remove((company,user),out var group)) return;
            targets=group.ToArray();
        }
        foreach(var target in targets) target.TrySetResult(true);
    }

    private sealed class Subscription(Action dispose) : IDisposable
    {
        private Action? action=dispose;
        public void Dispose()=>Interlocked.Exchange(ref action,null)?.Invoke();
    }
}
