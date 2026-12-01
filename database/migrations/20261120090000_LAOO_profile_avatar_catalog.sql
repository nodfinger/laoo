IF OBJECT_ID(N'dbo.TDADProfileAvatarSheet', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.TDADProfileAvatarSheet (
        CategoryCode varchar(20) NOT NULL CONSTRAINT PK_TDADProfileAvatarSheet PRIMARY KEY,
        ImageData varbinary(max) NOT NULL,
        CONSTRAINT CK_TDADProfileAvatarSheet_Category CHECK (CategoryCode IN ('people','animals','landscapes'))
    );
END;
