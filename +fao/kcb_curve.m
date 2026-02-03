function [Kcb_step, Kcb_tab_day, Kcb_day, Kcmax_day, h_day, meta] = kcb_curve(C, cl)
% KC_CURVE  Curva basal Kcb (FAO-56) con ajuste climático y Kcmax.
%
% Salidas:
%   Kcb_step     : Kcb ajustado en la base temporal de cl.t (horas o días)
%   Kcb_tab_day  : Kcb “de tabla” (sin ajuste) por día (trapezoide FAO)
%   Kcb_day      : Kcb ajustado por clima por día
%   Kcmax_day    : límite superior diario (Eq. 72, FAO-56)
%   h_day        : altura diaria del cultivo [m]
%   meta         : struct con u2_day, RHmin_day, t_daily, índices de etapas, etc.
%
% Referencias FAO-56:
% - Ajuste climático de Kcb (u2, RHmin, h): Ecuación (70). Ver Cap. 7.  (FAO-56)
% - Límite Kcmax: Ecuación (72)  ->  Kcmax = max( 1.2 + adj , Kcb + 0.05 )
% - Viento a 2 m desde z m: Ecuación (47) (perfil logarítmico) (Cap. 3)
% - Construcción diaria de Kcb por etapas: Eq. (66) + pasos listados en Cap. 7
%
% Notas:
% * Por práctica FAO, el ajuste climático se aplica a Kcb_mid y Kcb_end.
% * Kcb_ini no se ajusta.
% * Para viento: si solo tienes u10 (10 m), se convierte a u2 (2 m) con Eq. (47).
% * h_day: lineal de h_min (etapa inicial) a h_max (al final de desarrollo),
%          constante en media y final (tu preferencia).

%% Comentarios importantes
% Puede que sea conveniente limitar la magnitud del ajuste (FAO sugiere limitar |adj| para evitar valores extremos). 
% Podría añadir un adj = max(min(adj,0.2),-0.2); para ser conservador.
% No he añadido límites superiores explícitos a Kcmax (FAO sugiere algunos rangos, 
% sobre todo si hay advección fuerte o cultivos altos).

% ---------- 1) Eje temporal diario del ciclo ----------
L = [C.cultivo.etapa.L_ini, C.cultivo.etapa.L_des, ...
     C.cultivo.etapa.L_med, C.cultivo.etapa.L_fin];
Dtot = sum(L);
day0 = dateshift(cl.t(1),'start','day');
t_daily = (day0 + days(0:Dtot-1)).';

% Índices de cada etapa (útiles para aplicar reglas FAO)
i_ini  =        1 : L(1);
i_des  = (L(1)+1) : (L(1)+L(2));
i_mid  = (L(1)+L(2)+1) : (L(1)+L(2)+L(3));
i_late = (L(1)+L(2)+L(3)+1) : Dtot;

% ---------- 2) Kcb tabulado por etapas (trapezoide FAO) ----------
Kcb_ini = C.cultivo.Kcb_ini;
Kcb_mid = C.cultivo.Kcb_med;
Kcb_end = C.cultivo.Kcb_fin;  % asegúrate de tener este campo en C.cultivo

Kcb_tab_day = zeros(Dtot,1) + Kcb_ini;
if ~isempty(i_des)
    % desarrollo: lineal desde Kcb_ini a Kcb_mid (Eq. 66)
    Kcb_tab_day(i_des) = linspace(Kcb_ini, Kcb_mid, numel(i_des));
end
if ~isempty(i_mid),  Kcb_tab_day(i_mid)  = Kcb_mid; end
if ~isempty(i_late)
    % final: lineal desde Kcb_mid a Kcb_end (Eq. 66)
    Kcb_tab_day(i_late) = linspace(Kcb_mid, Kcb_end, numel(i_late));
end

% ---------- 3) Altura diaria h_day (m) ----------
% Crece linealmente h_min -> h_max a lo largo de la etapa de desarrollo,
% y se mantiene en h_max durante media y final.
hmin = C.cultivo.h_min;
hmax = C.cultivo.h_max;
h_day = zeros(Dtot,1) + hmin;
if ~isempty(i_des)
    h_day(i_des) = linspace(hmin, hmax, numel(i_des));
end
if ~isempty(i_mid),  h_day(i_mid)  = hmax; end
if ~isempty(i_late), h_day(i_late) = hmax; end

% ---------- 4) Variables climáticas diarias: RHmin y u2 ----------
% Emparejamos cl.daily con t_daily
Td = cl.daily;              % timetable con variables diarias
Td = Td(t_daily,:);         % reindexar al eje del cultivo

% A. HUMEDAD RELATIVA MÍNIMA (RHmin)
if any(strcmpi('RHmin', Td.Properties.VariableNames))
    RHmin_day = Td.RHmin;
elseif any(strcmpi('RHmin_pct', Td.Properties.VariableNames))
    RHmin_day = Td.RHmin_pct;
else
    RHmin_day = 45 + 0*t_daily;    % valor neutro recomendado
end

% B. VIENTO A 2 METROS (u2_day) - MEJORADO
% Intentamos calcular la MEDIA diaria desde los datos horarios (mucho más preciso)
if isfield(cl, 'hourly') && any(strcmpi('U10_ms', cl.hourly.Properties.VariableNames))
    % 1. Extraer viento horario a 10m
    u10_hourly = cl.hourly.U10_ms;
    
    % 2. Convertir horario a 2m (Factor ~0.748)
    % Eq. 47 FAO: u2 = u10 * 4.87 / ln(67.8*10 - 5.42)
    factor_wind = 4.87 / log(67.8*10 - 5.42);
    u2_hourly = u10_hourly * factor_wind;
    
    % 3. Calcular promedio diario usando retime de timetable
    % Creamos timetable temporal solo con viento 2m
    TT_wind = timetable(cl.hourly.Time, u2_hourly, 'VariableNames',{'u2'});
    TT_daily_mean = retime(TT_wind, 'daily', 'mean');
    
    % 4. Alinear con t_daily (el eje del cultivo)
    % Aseguramos que cubra las fechas del cultivo reindexando
    TT_aligned = retime(TT_daily_mean, t_daily, 'fillwithmissing'); 
    
    u2_day = TT_aligned.u2;
    
    % Rellenar posibles NaNs (si faltan horas) con valor por defecto
    u2_day(isnan(u2_day)) = 2.0;

elseif any(strcmpi('U10max_ms', Td.Properties.VariableNames))
    % FALLBACK: Si no hay horario, usamos el diario (aunque sea Max)
    % ADVERTENCIA: Usar U10_max sobreestima el Kcb. Se intenta compensar al 50%
    warning('Usando Viento Máximo diario para Kcb. Esto puede sobreestimar ETc.');
    u10_max = Td.U10max_ms;
    factor_wind = 4.87 / log(67.8*10 - 5.42);
    % Asumimos (atender con esto) que la media es aprox el 50% de la racha máxima
    u2_day = (u10_max * 0.5) * factor_wind; 
else
    u2_day = 2.0 + 0*t_daily;      % recomendación FAO si no hay datos
end

% ---------- 5) Ajuste climático de Kcb (Eq. 70) ----------
% adj = [0.04 (u2 - 2) - 0.004 (RHmin - 45)] * (h/3)^0.3
adj = (0.04*(u2_day - 2) - 0.004*(RHmin_day - 45)) .* (h_day/3).^0.3;

% Por práctica FAO, se ajustan Kcb_mid y Kcb_end (Kcb_ini NO se ajusta).
Kcb_day = Kcb_tab_day;
if ~isempty(i_mid),  Kcb_day(i_mid)  = Kcb_tab_day(i_mid)  + adj(i_mid);  end
if ~isempty(i_late) && Kcb_end >= 0.45
    Kcb_day(i_late) = Kcb_tab_day(i_late) + adj(i_late);
end
% (opcional) recorte suave a valores razonables
Kcb_day = max(Kcb_day, 0);

% ---------- 6) Límite superior Kcmax (Eq. 72) ----------
% Kcmax = max( 1.2 + adj , Kcb + 0.05 )
Kcmax_day = max(1.2 + adj, Kcb_day + 0.05);

% ---------- 7) Expandir a la base temporal de la simulación ----------
if C.sim.timebase == "hour"
    day_of_step = dateshift(cl.t,'start','day');
    [~,loc] = ismember(day_of_step, t_daily);
    loc(loc<1)=1; loc(loc>numel(Kcb_day))=numel(Kcb_day);
    Kcb_step = Kcb_day(loc);
else
    % base diaria: ya coincide
    Kcb_step = Kcb_day;
end

% ---------- 8) Meta/trazabilidad ----------
meta = struct( ...
    't_daily', t_daily, ...
    'idx_ini', i_ini, 'idx_des', i_des, 'idx_mid', i_mid, 'idx_late', i_late, ...
    'u2_day', u2_day, 'RHmin_day', RHmin_day, ...
    'Kcb_tab_day', Kcb_tab_day, 'Kcb_adj_day', Kcb_day);

end