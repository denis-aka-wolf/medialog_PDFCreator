using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;

internal static class TypeLibraryInspector
{
    private const int RegKindNone = 2;
    private const int MaxTypeDepth = 12;
    private const int MaxArrayDimensions = 16;

    [DllImport("oleaut32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    private static extern void LoadTypeLibEx(
        string fileName,
        int regKind,
        out ITypeLib typeLibrary);

    public static object Inspect(string path)
    {
        if (string.IsNullOrWhiteSpace(path))
            throw new ArgumentException("A Type Library path is required.", nameof(path));

        var fullPath = Path.GetFullPath(path);
        if (!File.Exists(fullPath))
            throw new FileNotFoundException("Type Library file was not found.", fullPath);

        ITypeLib? library = null;
        try
        {
            LoadTypeLibEx(fullPath, RegKindNone, out library);
            library.GetDocumentation(-1, out var libraryName, out var documentation,
                out var helpContext, out var helpFile);

            var types = new List<object>();
            var typeCount = library.GetTypeInfoCount();
            for (var typeIndex = 0; typeIndex < typeCount; typeIndex++)
            {
                library.GetTypeInfo(typeIndex, out var typeInfo);
                IntPtr typeAttrPointer = IntPtr.Zero;
                try
                {
                    typeInfo.GetTypeAttr(out typeAttrPointer);
                    var typeAttr = Marshal.PtrToStructure<TYPEATTR>(typeAttrPointer);
                    typeInfo.GetDocumentation(-1, out var typeName, out var typeDoc,
                        out _, out _);

                    var methods = new List<object>();
                    for (var functionIndex = 0; functionIndex < typeAttr.cFuncs; functionIndex++)
                    {
                        IntPtr functionPointer = IntPtr.Zero;
                        try
                        {
                            typeInfo.GetFuncDesc(functionIndex, out functionPointer);
                            var function = Marshal.PtrToStructure<FUNCDESC>(functionPointer);
                            var names = new string[Math.Max(1, function.cParams + 1)];
                            typeInfo.GetNames(function.memid, names, names.Length, out var namesRead);

                            var parameters = new List<object>();
                            var parameterSize = Marshal.SizeOf<ELEMDESC>();
                            for (var parameterIndex = 0; parameterIndex < function.cParams; parameterIndex++)
                            {
                                var parameterPointer = IntPtr.Add(
                                    function.lprgelemdescParam, parameterIndex * parameterSize);
                                var parameter = Marshal.PtrToStructure<ELEMDESC>(parameterPointer);
                                parameters.Add(new
                                {
                                    name = parameterIndex + 1 < namesRead
                                        ? names[parameterIndex + 1]
                                        : $"arg{parameterIndex + 1}",
                                    vartype = DescribeType(typeInfo, parameter.tdesc, 0),
                                    vartypeCode = parameter.tdesc.vt,
                                    flags = parameter.desc.paramdesc.wParamFlags,
                                    flagNames = DescribeParameterFlags(parameter.desc.paramdesc.wParamFlags)
                                });
                            }

                            methods.Add(new
                            {
                                name = namesRead > 0 ? names[0] : $"DISPID_{function.memid}",
                                dispid = function.memid,
                                invokeKind = function.invkind.ToString(),
                                functionKind = function.funckind.ToString(),
                                callingConvention = function.callconv.ToString(),
                                returnType = DescribeType(typeInfo, function.elemdescFunc.tdesc, 0),
                                returnTypeCode = function.elemdescFunc.tdesc.vt,
                                parameters
                            });
                        }
                        finally
                        {
                            if (functionPointer != IntPtr.Zero)
                                typeInfo.ReleaseFuncDesc(functionPointer);
                        }
                    }

                    var variables = new List<object>();
                    for (var variableIndex = 0; variableIndex < typeAttr.cVars; variableIndex++)
                    {
                        IntPtr variablePointer = IntPtr.Zero;
                        try
                        {
                            typeInfo.GetVarDesc(variableIndex, out variablePointer);
                            var variable = Marshal.PtrToStructure<VARDESC>(variablePointer);
                            var variableNames = new string[1];
                            typeInfo.GetNames(variable.memid, variableNames, 1, out var variableNamesRead);
                            variables.Add(new
                            {
                                name = variableNamesRead > 0
                                    ? variableNames[0]
                                    : $"DISPID_{variable.memid}",
                                dispid = variable.memid,
                                variableKind = variable.varkind.ToString(),
                                vartype = DescribeType(typeInfo, variable.elemdescVar.tdesc, 0),
                                vartypeCode = variable.elemdescVar.tdesc.vt,
                                flags = variable.wVarFlags
                            });
                        }
                        finally
                        {
                            if (variablePointer != IntPtr.Zero)
                                typeInfo.ReleaseVarDesc(variablePointer);
                        }
                    }

                    types.Add(new
                    {
                        name = typeName,
                        guid = typeAttr.guid,
                        kind = typeAttr.typekind.ToString(),
                        typeFlags = typeAttr.wTypeFlags,
                        majorVersion = typeAttr.wMajorVerNum,
                        minorVersion = typeAttr.wMinorVerNum,
                        functionCount = typeAttr.cFuncs,
                        variableCount = typeAttr.cVars,
                        documentation = typeDoc,
                        methods,
                        variables
                    });
                }
                finally
                {
                    if (typeAttrPointer != IntPtr.Zero)
                        typeInfo.ReleaseTypeAttr(typeAttrPointer);
                    if (Marshal.IsComObject(typeInfo))
                        Marshal.ReleaseComObject(typeInfo);
                }
            }

            return new
            {
                path = fullPath,
                libraryName,
                documentation,
                helpContext,
                helpFile,
                typeCount,
                types
            };
        }
        finally
        {
            if (library is not null && Marshal.IsComObject(library))
                Marshal.ReleaseComObject(library);
        }
    }

    private static string DescribeParameterFlags(PARAMFLAG parameterFlags)
    {
        var flags = (short)parameterFlags;
        var names = new List<string>();
        if ((flags & 0x01) != 0) names.Add("FIN");
        if ((flags & 0x02) != 0) names.Add("FOUT");
        if ((flags & 0x04) != 0) names.Add("FLCID");
        if ((flags & 0x08) != 0) names.Add("FRETVAL");
        if ((flags & 0x10) != 0) names.Add("FOPT");
        if ((flags & 0x20) != 0) names.Add("FHASDEFAULT");
        if ((flags & 0x40) != 0) names.Add("FHASCUSTDATA");
        return names.Count == 0 ? "none" : string.Join("|", names);
    }

    private static string DescribeType(ITypeInfo owner, TYPEDESC descriptor, int depth)
    {
        var type = (VarEnum)descriptor.vt;
        if (depth >= MaxTypeDepth)
            return $"{type}(depth-limit)";

        if (type is VarEnum.VT_PTR or VarEnum.VT_SAFEARRAY)
        {
            if (descriptor.lpValue == IntPtr.Zero)
                return $"{type}<unknown>";

            var nested = Marshal.PtrToStructure<TYPEDESC>(descriptor.lpValue);
            return $"{type}<{DescribeType(owner, nested, depth + 1)}>";
        }

        if (type == VarEnum.VT_USERDEFINED)
        {
            if (descriptor.lpValue == IntPtr.Zero)
                return "USERDEFINED<unknown>";

            ITypeInfo? referencedInfo = null;
            IntPtr referencedAttrPointer = IntPtr.Zero;
            try
            {
                var href = Marshal.ReadInt32(descriptor.lpValue);
                owner.GetRefTypeInfo(href, out referencedInfo);
                referencedInfo.GetTypeAttr(out referencedAttrPointer);
                var attr = Marshal.PtrToStructure<TYPEATTR>(referencedAttrPointer);
                referencedInfo.GetDocumentation(-1, out var name, out _, out _, out _);

                if (attr.typekind == TYPEKIND.TKIND_ALIAS)
                    return $"ALIAS<{name}:{DescribeType(referencedInfo, attr.tdescAlias, depth + 1)}>";

                return $"USERDEFINED<{name};{attr.typekind};{attr.guid}>";
            }
            catch (COMException error)
            {
                return $"USERDEFINED<unresolved:{error.HResult:X8}>";
            }
            finally
            {
                if (referencedAttrPointer != IntPtr.Zero && referencedInfo is not null)
                    referencedInfo.ReleaseTypeAttr(referencedAttrPointer);
                if (referencedInfo is not null && Marshal.IsComObject(referencedInfo))
                    Marshal.ReleaseComObject(referencedInfo);
            }
        }

        if (type == VarEnum.VT_CARRAY)
            return DescribeCArray(descriptor.lpValue, owner, depth + 1);

        return type.ToString();
    }

    private static string DescribeCArray(IntPtr arrayDescriptor, ITypeInfo owner, int depth)
    {
        if (arrayDescriptor == IntPtr.Zero)
            return "CARRAY<unknown>";

        var typeDescriptorSize = Marshal.SizeOf<TYPEDESC>();
        var dimensionCount = unchecked((ushort)Marshal.ReadInt16(
            arrayDescriptor, typeDescriptorSize));
        if (dimensionCount == 0 || dimensionCount > MaxArrayDimensions)
            return $"CARRAY<invalid-dimensions:{dimensionCount}>";

        var elementDescriptor = Marshal.PtrToStructure<TYPEDESC>(arrayDescriptor);
        var boundsOffset = (typeDescriptorSize + sizeof(short) + 3) & ~3;
        var bounds = new List<string>(dimensionCount);
        for (var dimension = 0; dimension < dimensionCount; dimension++)
        {
            var offset = boundsOffset + dimension * 8;
            var elementCount = unchecked((uint)Marshal.ReadInt32(arrayDescriptor, offset));
            var lowerBound = Marshal.ReadInt32(arrayDescriptor, offset + 4);
            bounds.Add($"{lowerBound}..{(long)lowerBound + elementCount - 1}");
        }

        return $"CARRAY<{DescribeType(owner, elementDescriptor, depth)}; " +
               $"dimensions={dimensionCount}; bounds=[{string.Join(", ", bounds)}]>";
    }
}
