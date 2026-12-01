using LaooApi.Services;
using Laoo.Shared.Contracts;

var levels = new[] { new ApprovalLevel("1","R1","R1",1), new ApprovalLevel("2","R2","R2",2), new ApprovalLevel("3","R3","R3",3), new ApprovalLevel("4","R4","R4",4) };
var seniorTree = new Dictionary<long,SeniorSupervisorChain.Supervisor> {
    [3] = new(2,"2",true), [2] = new(1,"1",true)
};
var chain = SeniorSupervisorChain.Resolve(4,"4",2,["1","2","3","4"],levels,[(3,"3")],seniorTree);
if (!chain.SequenceEqual(new long[] { 3, 2 })) throw new Exception("R4 must route to its R3 then R2.");
var direct = SeniorSupervisorChain.Resolve(3,"3",2,["1","2","3","4"],levels,[],seniorTree);
if (!direct.SequenceEqual(new long[] { 2, 1 })) throw new Exception("R3 must route to its R2 then R1.");
try {
    SeniorSupervisorChain.Resolve(8,"3",1,["1","2","3","4"],levels,[(2,"2")],seniorTree);
    throw new Exception("An unassigned R3 must not use another branch.");
} catch (InvalidOperationException) { }
try {
    SeniorSupervisorChain.Resolve(4,"4",1,["1","2","3","4"],levels,[(2,"2")],seniorTree);
    throw new Exception("A missing R3 must not skip to another supervisor.");
} catch (InvalidOperationException) { }

var positions = new List<ApprovalStagePolicy.Position>
{
    new("MANAGER", new HashSet<long> { 1, 2 }),
    new("FINANCE", new HashSet<long> { 3 })
};
var approval = new ApprovalStagePolicy.Decision(1, new HashSet<string> { "MANAGER" });
var any = ApprovalStagePolicy.Evaluate("ANY", positions, [approval]);
if (!any.Complete || any.EligibleEmployees.Count != 0) throw new Exception("ANY must finish after one position approves.");
var all = ApprovalStagePolicy.Evaluate("ALL", positions, [approval]);
if (all.Complete || !all.EligibleEmployees.SetEquals(new long[] { 3 })) throw new Exception("ALL must wait for the remaining position.");
var final = ApprovalStagePolicy.Evaluate("ALL", positions, [approval, new(3, new HashSet<string> { "FINANCE" })]);
if (!final.Complete) throw new Exception("ALL must complete once each position approves.");
var forged = ApprovalStagePolicy.Evaluate("ANY", positions, [new(99, new HashSet<string> { "MANAGER" })]);
if (forged.Complete) throw new Exception("An ineligible employee cannot approve a position.");
Console.WriteLine("Approval stage policy: ANY, ALL, eligibility and completion passed.");

var special = new[] {
    new SpecialApprovalPlan.Segment(SpecialApprovalPlan.Kind.Employee, null, "ALL", [], [10, 11]),
    new SpecialApprovalPlan.Segment(SpecialApprovalPlan.Kind.Level, 2, "ANY", [], []),
    new SpecialApprovalPlan.Segment(SpecialApprovalPlan.Kind.Position, null, "ANY", ["MANAGER"], [])
};
SpecialApprovalPlan.Validate(special);
if (SpecialApprovalPlan.LevelAnchor(0, 4, null) != 4 || SpecialApprovalPlan.LevelAnchor(1, 4, 11) != 11)
    throw new Exception("A later level segment must use the actual last approver, not the owner.");
var rejectedMissingAnchor = false;
try { SpecialApprovalPlan.LevelAnchor(1, 4, null); }
catch (InvalidOperationException) { rejectedMissingAnchor = true; }
if (!rejectedMissingAnchor) throw new Exception("Missing final approver was accepted.");
SpecialApprovalPlan.ValidateCandidates([12, 13], [10, 11]);
var rejectedRepeated = false;
try { SpecialApprovalPlan.ValidateCandidates([11, 12], [10, 11]); }
catch (InvalidOperationException) { rejectedRepeated = true; }
if (!rejectedRepeated) throw new Exception("Repeated approver was accepted.");
var rejectedRepeatedEmployee = false;
try { SpecialApprovalPlan.Validate([special[0], new(SpecialApprovalPlan.Kind.Employee, null, "ANY", [], [10])]); }
catch (ArgumentException) { rejectedRepeatedEmployee = true; }
if (!rejectedRepeatedEmployee) throw new Exception("Repeated employee was accepted.");
Console.WriteLine("Special approval: mixed segments, actual final approver and duplicate checks passed.");
long? observedAnchor = null;
var resolved = await SpecialApprovalPlan.ResolveNextAsync(special, 1, 4, 11, [10, 11],
    (anchor, count, ct) => { observedAnchor = anchor; return Task.FromResult<IReadOnlyList<long>>([12, 13]); },
    (position, ct) => Task.FromResult<IReadOnlyList<long>>([]),
    (employee, ct) => Task.FromResult(true), CancellationToken.None);
if (observedAnchor != 11 || resolved.Count != 2 || resolved[0].Groups[0].EmployeeIds[0] != 12)
    throw new Exception("Dynamic levels did not use the final approving employee in order.");
var rejectedDynamicRepeat = false;
try {
    await SpecialApprovalPlan.ResolveNextAsync(special, 1, 4, 11, [10, 11],
        (anchor, count, ct) => Task.FromResult<IReadOnlyList<long>>([11, 12]),
        (position, ct) => Task.FromResult<IReadOnlyList<long>>([]),
        (employee, ct) => Task.FromResult(true), CancellationToken.None);
} catch (InvalidOperationException) { rejectedDynamicRepeat = true; }
if (!rejectedDynamicRepeat) throw new Exception("Dynamic repeated approver was accepted.");
Console.WriteLine("Special approval: dynamic level resolution and duplicate prevention passed.");
var mutableEmployees = new List<long> { 51 };
var snapshotSource = new List<SpecialApprovalPlan.Segment> {
    new(SpecialApprovalPlan.Kind.Employee, null, "ANY", [], mutableEmployees)
};
var snapshotJson = SpecialApprovalSnapshot.Create(snapshotSource);
mutableEmployees[0] = 52;
var savedSnapshot = SpecialApprovalSnapshot.Read(snapshotJson);
if (savedSnapshot.Segments[0].Employees[0] != 51)
    throw new Exception("A submitted route must not change when its configuration changes.");
var invalidSnapshotRejected = false;
try { SpecialApprovalSnapshot.Read("{\"version\":99,\"segments\":[]}"); }
catch (InvalidOperationException) { invalidSnapshotRejected = true; }
if (!invalidSnapshotRejected) throw new Exception("Unknown route snapshot version was accepted.");
invalidSnapshotRejected = false;
try { SpecialApprovalSnapshot.Read("{\"version\":1,\"segments\":[{\"type\":\"Employee\",\"condition\":\"ANY\",\"employees\":null,\"positions\":[]}]}"); }
catch (InvalidOperationException) { invalidSnapshotRejected = true; }
if (!invalidSnapshotRejected) throw new Exception("A damaged route snapshot was accepted.");
Console.WriteLine("Special approval: submitted route snapshot remains immutable.");
