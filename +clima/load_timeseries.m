function cl = load_timeseries(C)
% LOAD_TIMESERIES  Lee históricos (Open-Meteo) y entrega series por paso
% (hora o día) ya recortadas al ciclo del cultivo.

cl = struct();
cl.timebase = string(C.sim.timebase);

% Ventana de simulación (ESTO SE DEJA IGUAL)
dias = C.cultivo.etapa.L_ini + C.cultivo.etapa.L_des + ...
       C.cultivo.etapa.L_med + C.cultivo.etapa.L_fin;
t0 = datetime(C.cultivo.fecha_siembra,'InputFormat','dd-MM-yyyy');
t1 = t0 + days(dias); 
% t1 es exactamente la medianoche del día final.

% Carpeta del sitio
root     = C.paths.root_dir;
climadir = fullfile(root,'data','clima');
site_dir = resolve_site_dir(climadir, C.cultivo.ubicacion);

f_daily  = pick_first(site_dir, 'historico_diario_*.csv');
f_hourly = pick_first(site_dir, 'historico_horario_*.csv');

% ===== DIARIO =====
Tday = read_openmeteo_csv(f_daily,'daily');
Tday.Properties.VariableNames = matlab.lang.makeValidName(Tday.Properties.VariableNames);
mapD = struct( ...
 'ET0_mm','et0_fao_evapotranspiration', ...
 'RHmin','relative_humidity_2m_min', ...
 'RHmax','relative_humidity_2m_max', ...
 'U10max_ms','wind_speed_10m_max', ...
 'Rg_MJm2','shortwave_radiation_sum', ...
 'Prec_mm','precipitation_sum', ...
 'Tmax_C','temperature_2m_max', ...
 'Tmin_C','temperature_2m_min');
Tday = unify_by_pattern(Tday, mapD);

% Filtro diario (Este suele quedarse normal, de 00 a 00)
Tday = Tday(Tday.Time >= t0 & Tday.Time < t1, :); 

% ===== HORARIO =====
Thour = read_openmeteo_csv(f_hourly,'hourly');
Thour.Properties.VariableNames = matlab.lang.makeValidName(Thour.Properties.VariableNames);
mapH = struct( ...
 'T_C','temperature_2m', ...
 'RH','relative_humidity_2m', ...
 'Rg_Wm2','shortwave_radiation', ...
 'U10_ms','wind_speed_10m', ...
 'Psurf_hPa','surface_pressure', ...
 'Prec_mm','precipitation', ...
 'Rain_mm','rain', ...
 'ET0_mm','et0_fao_evapotranspiration');
Thour = unify_by_pattern(Thour, mapH);

% --- AQUÍ ESTÁ EL CAMBIO CLAVE ---
% Inicio: t0 + 1 hora (saltamos las 00:00 iniciales)
% Fin:    <= t1 (incluimos las 00:00 del día siguiente)
Thour = Thour(Thour.Time >= (t0 + hours(1)) & Thour.Time <= t1, :);
% ---------------------------------

% Guardar completos
cl.daily  = Tday;
cl.hourly = Thour;

% ===== Serie por paso =====
if cl.timebase == "hour"
    cl.t   = Thour.Time;
    cl.ET0 = fill0(Thour.ET0_mm);
    P = Thour.Prec_mm;
    use_rain = isnan(P) | (P==0 & ~isnan(Thour.Rain_mm));
    P(use_rain) = Thour.Rain_mm(use_rain);
    cl.P = fill0(P);
    cl.HRmin = Thour.RH;
    cl.u2 = Thour.U10_ms; % Recuerda ajustar esto externamente como dijiste (10m -> 2m)
else
    cl.t    = Tday.Time;
    cl.ET0  = fill0(Tday.ET0_mm);
    cl.P    = fill0(Tday.Prec_mm);
    cl.Tmax = Tday.Tmax_C;
    cl.Tmin = Tday.Tmin_C;
    cl.RHmin = Tday.RHmin;
    cl.U10max = Tday.U10max_ms;
end
end

% ----------------- helpers -----------------

function site_dir = resolve_site_dir(base_dir, ubicacion)
lst = dir(base_dir); lst = lst([lst.isdir]);
names = setdiff({lst.name},{'.','..'});
idx = find(contains(lower(names), lower(string(ubicacion))),1);
if isempty(idx), idx = 1; end
site_dir = fullfile(base_dir, names{idx});
end

function file = pick_first(folder, pattern)
s = dir(fullfile(folder, pattern));
assert(~isempty(s), "No se encontró archivo con patrón %s en %s", pattern, folder);
[~,idx] = sort([s.datenum]);  file = fullfile(folder, s(idx(end)).name);
end

function TT = read_openmeteo_csv(file, mode)
% CSV con 1–2 líneas meta y luego cabecera "time,..."
fid = fopen(file,'r'); assert(fid>0);
cleanup = onCleanup(@() fclose(fid));
hdrLine = 1; found = false; lineIdx = 0;
while true
    tline = fgetl(fid);
    if ~ischar(tline), break; end
    lineIdx = lineIdx + 1;
    if startsWith(tline,'time,'); hdrLine = lineIdx; found = true; break; end
end
assert(found, 'No se encontró cabecera "time," en %s', file);

opts = detectImportOptions(file, 'Delimiter', ',', ...
                           'VariableNamingRule','modify');  % evita warning
opts.VariableNamesLine = hdrLine;
if isprop(opts,'DataLines'); opts.DataLines = [hdrLine+1, Inf]; end   % set después
warning('off','MATLAB:table:ModifiedAndSavedVarnames');
T = readtable(file, opts);
warning('on','MATLAB:table:ModifiedAndSavedVarnames');

% Asegurar datetime y convertir a timetable con RowTimes=Time
if strcmpi(mode,'daily')
    timevec = datetime(T.time,'InputFormat','yyyy-MM-dd');
else
    timevec = datetime(T.time,'InputFormat','yyyy-MM-dd''T''HH:mm');
end
TT = table2timetable(T, 'RowTimes', timevec);   % RowTimes se llama 'Time' por diseño. :contentReference[oaicite:2]{index=2}
end

function TT = unify_by_pattern(TT, varmap)
% Renombra/crea variables segun patrones; no toca los RowTimes.
vn = TT.Properties.VariableNames;
vn_clean = lower(regexprep(vn, '\W', ''));

keys = fieldnames(varmap);
keep = {};    % ¡no metas 'time' aquí! (RowTimes no es VariableName)
for i = 1:numel(keys)
    outName = keys{i};
    pat     = lower(regexprep(varmap.(outName), '\W', ''));
    hit = find(contains(vn_clean, pat), 1);
    if ~isempty(hit)
        TT.Properties.VariableNames{vn{hit}} = outName;
        keep{end+1} = outName; %#ok<AGROW>
    else
        TT.(outName) = NaN(height(TT),1);
        keep{end+1} = outName;
    end
end
TT = TT(:, keep);
end

function x = fill0(x), x = fillmissing(x,'constant',0); end