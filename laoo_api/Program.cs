using System.Text;
using LaooApi.Data;
using LaooApi.Security;
using LaooApi.Services;
using Laoo.Service.Api.Endpoints;
using Laoo.Service.Api.Infrastructure.Database;
using LaooFiveSModule;
using LaooGatePassModule;
using LaooSurveyModule;
using LaooExpenseModule;
using LaooProjectModule;
using LaooProviderModule;
using LaooSchoolModule;
using Laoo.SchoolFood;
using Laoo.Sport;
using Laoo.Patrol;
using Laoo.DigitalChecklist;
using LaooDocumentControlModule;
using LaooKnowledgeModule;
using LaooMemoModule;
using LaooIntranetModule;
using LaooPurchasingModule;
using LaooPaperlessModule;
using LaooSapPmsModule;
using LaooVoteModule;
using LaooPosModule;
using LaooSalesModule;
using LaooEvaluationModule;
using LaooEvaluationModule.Services;
using LaooMeetingApi.Services;
using Laoo.Shared.Contracts.Evaluations;
using LaooTrainingModule;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.Data.SqlClient;
using Microsoft.IdentityModel.Tokens;
using Microsoft.OpenApi.Models;
using System.Threading.RateLimiting;

var builder = WebApplication.CreateBuilder(args);
builder.Services.AddSingleton<NotificationSignal>();
builder.Services.AddHostedService<NotificationOutboxWorker>();
builder.Services.AddHostedService<LaooApi.Services.Assistant.ChatReviewRetentionWorker>();

builder.Configuration
    .AddJsonFile("appsettings.json", optional: false, reloadOnChange: true)
    .AddJsonFile(
        $"appsettings.{builder.Environment.EnvironmentName}.json",
        optional: true,
        reloadOnChange: true)
    .AddJsonFile("local.json", optional: true, reloadOnChange: true)
    .AddEnvironmentVariables();

// Plesk/IIS captures stdout. Avoid the Windows Event Log provider because
// application-pool identities commonly cannot create or write Event sources.
builder.Logging.ClearProviders();
builder.Logging.AddConfiguration(builder.Configuration.GetSection("Logging"));
builder.Logging.AddConsole();
builder.Logging.AddDebug();

builder.Services
    .AddControllers()
    .AddApplicationPart(typeof(LaooServiceModule.ServiceModuleMarker).Assembly)
    .AddApplicationPart(typeof(LaooMeetingApi.Controllers.MeetingRoomBookingController).Assembly)
    .AddApplicationPart(typeof(LaooVisitorModule.Controllers.VisitorStatusController).Assembly)
    .AddApplicationPart(typeof(LaooTimeModule.TimeModuleMarker).Assembly)
    .AddApplicationPart(typeof(FiveSModuleMarker).Assembly)
    .AddApplicationPart(typeof(GatePassModuleMarker).Assembly)
    .AddApplicationPart(typeof(SurveyModuleMarker).Assembly)
    .AddApplicationPart(typeof(ExpenseModuleMarker).Assembly)
    .AddApplicationPart(typeof(ProjectModuleMarker).Assembly)
    .AddApplicationPart(typeof(ProviderModuleMarker).Assembly)
    .AddApplicationPart(typeof(SchoolModuleMarker).Assembly)
    .AddApplicationPart(typeof(SchoolFoodModuleMarker).Assembly)
    .AddApplicationPart(typeof(SportModuleMarker).Assembly)
    .AddApplicationPart(typeof(Laoo.Market.MarketModuleMarker).Assembly)
    .AddApplicationPart(typeof(Laoo.Rental.RentalModuleMarker).Assembly)
    .AddApplicationPart(typeof(Laoo.Booking.BookingModuleMarker).Assembly)
    .AddApplicationPart(typeof(Laoo.Pet.PetModuleMarker).Assembly)
    .AddApplicationPart(typeof(Laoo.Site.SiteModuleMarker).Assembly)
    .AddApplicationPart(typeof(PatrolModuleMarker).Assembly)
    .AddApplicationPart(typeof(DigitalChecklistModuleMarker).Assembly)
    .AddApplicationPart(typeof(DocumentControlModuleMarker).Assembly)
    .AddApplicationPart(typeof(KnowledgeModuleMarker).Assembly)
    .AddApplicationPart(typeof(MemoModuleMarker).Assembly)
    .AddApplicationPart(typeof(IntranetModuleMarker).Assembly)
    .AddApplicationPart(typeof(PurchasingModuleMarker).Assembly)
    .AddApplicationPart(typeof(PaperlessModuleMarker).Assembly)
    .AddApplicationPart(typeof(SapPmsModuleMarker).Assembly)
    .AddApplicationPart(typeof(VoteModuleMarker).Assembly)
    .AddApplicationPart(typeof(PosModuleMarker).Assembly)
    .AddApplicationPart(typeof(SalesModuleMarker).Assembly)
    .AddApplicationPart(typeof(EvaluationModuleMarker).Assembly)
    .AddApplicationPart(typeof(TrainingModuleMarker).Assembly);
builder.Services.AddProblemDetails(options =>
{
    options.CustomizeProblemDetails = context =>
    {
        context.ProblemDetails.Extensions["traceId"] =
            context.HttpContext.TraceIdentifier;
    };
});
builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSingleton<ISqlConnectionChecker, SqlConnectionChecker>();

var dataProtection = builder.Services
    .AddDataProtection()
    .SetApplicationName(
        builder.Configuration["DataProtection:ApplicationName"] ?? "Laoo.Service.Api");
var keyRingPath = builder.Configuration["DataProtection:KeyRingPath"]?.Trim();
if (!string.IsNullOrWhiteSpace(keyRingPath))
{
    Directory.CreateDirectory(keyRingPath);
    dataProtection.PersistKeysToFileSystem(new DirectoryInfo(keyRingPath));
}
else if (builder.Environment.IsProduction())
{
    throw new InvalidOperationException(
        "DataProtection:KeyRingPath is required in the Production environment.");
}

builder.Services.AddSwaggerGen(options =>
{
    options.CustomSchemaIds(type =>
        (type.FullName ?? type.Name).Replace('+', '.'));

    options.AddSecurityDefinition(
        "Bearer",
        new OpenApiSecurityScheme
        {
            Name = "Authorization",
            Type = SecuritySchemeType.Http,
            Scheme = "bearer",
            BearerFormat = "JWT",
            In = ParameterLocation.Header,
            Description = "ใส่ JWT Access Token สำหรับทดสอบ API ที่ต้อง Login"
        });

    options.AddSecurityRequirement(
        new OpenApiSecurityRequirement
        {
            {
                new OpenApiSecurityScheme
                {
                    Reference = new OpenApiReference
                    {
                        Type = ReferenceType.SecurityScheme,
                        Id = "Bearer"
                    }
                },
                Array.Empty<string>()
            }
        });
});

builder.Services.Configure<JwtOptions>(
    builder.Configuration.GetSection(JwtOptions.SectionName));

builder.Services.AddSingleton<SqlConnectionFactory>();
builder.Services.AddScoped<DatabaseRouteResolver>();
builder.Services.AddSingleton<PasswordService>();
builder.Services.AddSingleton<LaooApi.Ocr.IBusinessCardOcr, LaooApi.Ocr.TesseractBusinessCardOcr>();
builder.Services.AddSingleton<CompanySetupSecretService>();
builder.Services.AddSingleton<IDigitalChecklistEmailSender, DigitalChecklistEmailSender>();
builder.Services.AddSingleton<JwtTokenService>();
builder.Services.AddScoped<DatabaseSeeder>();
builder.Services.AddScoped<AuthenticationService>();
builder.Services.AddHostedService<DigitalChecklistScheduleWorker>();
builder.Services.AddScoped<PasswordResetService>();
builder.Services.AddScoped<CompanyPersonService>();
builder.Services.AddScoped<IEvaluationSourceCompletedPublisher, EvaluationSourceCompletedPublisher>();
builder.Services.AddHostedService<MeetingEvaluationCompletionWorker>();
builder.Services.AddHostedService<EvaluationRoundClosingWorker>();

var jwtOptions = builder.Configuration
    .GetSection(JwtOptions.SectionName)
    .Get<JwtOptions>()
    ?? throw new InvalidOperationException("ไม่พบการตั้งค่า Jwt");

if (string.IsNullOrWhiteSpace(jwtOptions.SecretKey) ||
    jwtOptions.SecretKey.Length < 32)
{
    throw new InvalidOperationException(
        "กรุณากำหนด Jwt:SecretKey ใน local.json อย่างน้อย 32 ตัวอักษร");
}

builder.Services
    .AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.TokenValidationParameters = new TokenValidationParameters
        {
            ValidateIssuer = true,
            ValidIssuer = jwtOptions.Issuer,
            ValidateAudience = true,
            ValidAudience = jwtOptions.Audience,
            ValidateIssuerSigningKey = true,
            IssuerSigningKey = new SymmetricSecurityKey(
                Encoding.UTF8.GetBytes(jwtOptions.SecretKey)),
            ValidateLifetime = true,
            ClockSkew = TimeSpan.FromMinutes(1)
        };

        if (builder.Environment.IsDevelopment())
        {
            options.Events = new JwtBearerEvents
            {
                OnAuthenticationFailed = context =>
                {
                    Console.WriteLine(
                        $"JWT authentication failed: {context.Exception.GetType().Name}");
                    return Task.CompletedTask;
                },
                OnTokenValidated = _ =>
                {
                    Console.WriteLine("JWT token validated.");
                    return Task.CompletedTask;
                },
                OnChallenge = context =>
                {
                    Console.WriteLine($"JWT challenge: {context.Error}");
                    return Task.CompletedTask;
                }
            };
        }
    });

builder.Services.AddAuthorization();

builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    options.AddPolicy("authentication", httpContext =>
        RateLimitPartition.GetFixedWindowLimiter(
            partitionKey: httpContext.Connection.RemoteIpAddress?.ToString()
                ?? "unknown",
            factory: _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 10,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
                AutoReplenishment = true
            }));
    options.AddPolicy("provider-review", httpContext =>
        RateLimitPartition.GetFixedWindowLimiter(
            partitionKey: httpContext.User.FindFirst("user_id")?.Value
                ?? httpContext.Connection.RemoteIpAddress?.ToString()
                ?? "unknown",
            factory: _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 20,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
                AutoReplenishment = true
            }));
});

var allowedCorsOrigins = builder.Configuration
    .GetSection("Cors:AllowedOrigins")
    .Get<string[]>()
    ?.Where(origin => !string.IsNullOrWhiteSpace(origin))
    .Select(origin => origin.Trim().TrimEnd('/'))
    .Distinct(StringComparer.OrdinalIgnoreCase)
    .ToArray() ?? [];

builder.Services.AddCors(options =>
{
    options.AddPolicy("FlutterDevelopment", policy =>
    {
        policy.AllowAnyOrigin()
              .AllowAnyHeader()
              .AllowAnyMethod();
    });

    options.AddPolicy("ConfiguredClients", policy =>
    {
        if (allowedCorsOrigins.Length > 0)
        {
            policy.WithOrigins(allowedCorsOrigins)
                  .AllowAnyHeader()
                  .AllowAnyMethod();
        }
    });
});

var seedEnabled = builder.Configuration.GetValue<bool>("SeedData:Enabled");
if (seedEnabled && builder.Environment.IsProduction())
{
    throw new InvalidOperationException(
        "SeedData cannot be enabled in the Production environment.");
}

if (seedEnabled)
{
    DatabaseSeeder.ValidateConfiguration(builder.Configuration);
}

var app = builder.Build();

app.UseExceptionHandler(errorApp => errorApp.Run(async context =>
{
    var exception = context.Features
        .Get<Microsoft.AspNetCore.Diagnostics.IExceptionHandlerFeature>()?.Error;
    var description = exception switch
    {
        SqlException { Number: 207 } =>
            "API อ้างอิงคอลัมน์ที่ไม่พบในฐานข้อมูล กรุณาแจ้งผู้ดูแลตรวจสอบชื่อคอลัมน์และความเข้ากันได้ของ API กับฐานข้อมูล โดยใช้รหัสติดตามนี้ตรวจสอบ API log",
        SqlException { Number: 208 } =>
            "API อ้างอิงตารางหรือวิวที่ไม่พบในฐานข้อมูล กรุณาแจ้งผู้ดูแลตรวจสอบฐานข้อมูลที่เชื่อมต่อและโครงสร้างที่ API ต้องใช้ โดยใช้รหัสติดตามนี้ตรวจสอบ API log",
        _ => "API ไม่สามารถดำเนินการได้ กรุณาตรวจสอบการเชื่อมต่อฐานข้อมูลหรือดู API log ด้วยรหัสติดตามนี้",
    };

    context.Response.StatusCode = StatusCodes.Status500InternalServerError;
    context.Response.ContentType = "application/json; charset=utf-8";
    await context.Response.WriteAsJsonAsync(new
    {
        message = "เกิดข้อผิดพลาดในการเรียก API",
        description,
        traceId = context.TraceIdentifier,
    });
}));

if (app.Environment.IsDevelopment())
{
    app.UseSwagger();
    app.UseSwaggerUI();
    app.UseCors("FlutterDevelopment");
}
else
{
    app.UseCors("ConfiguredClients");
}

if (!app.Environment.IsDevelopment())
{
    app.UseHsts();
    app.UseHttpsRedirection();
}

app.UseRateLimiter();
app.UseAuthentication();
app.UseAuthorization();

app.MapControllers();
app.MapSystemInfoEndpoints();

if (seedEnabled)
{
    using var scope = app.Services.CreateScope();
    var seeder = scope.ServiceProvider.GetRequiredService<DatabaseSeeder>();
    await seeder.SeedAsync();
}

app.Run();
