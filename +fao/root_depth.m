function [Zr, Zr_day] = root_depth(C, tvec)
% ROOT_DEPTH  Profundidad de raíces efectiva Zr (en cm) alineada con el
% vector de tiempo de simulación (horario o diario).
%
% Lógica FAO-56 (uso operativo):
%  - L_ini:   Zr = Zr_min (constante)
%  - L_des:   Zr crece linealmente desde Zr_min hasta Zr_max
%  - L_med:   Zr = Zr_max (constante)
%  - L_fin:   Zr = Zr_max (constante)
%
% Entradas:
%   C     : struct de configuración (conf) con:
%             C.cultivo.etapa.L_ini, L_des, L_med, L_fin (en días)
%             C.cultivo.Zr_min, Zr_max (en metros; FAO-56 da rangos típicos)
%             C.sim.timebase = "hour" o "day"
%   tvec  : vector datetime con los instantes del paso (cl.t)
%
% Salidas:
%   Zr      : vector (mismo tamaño que tvec), en cm
%   Zr_day  : vector diario de longitud sum(L_*), en cm (útil para depurar/plot)
%
% Notas:
%  - FAO-56 trabaja con Zr en [m] como "profundidad radicular efectiva".
%    Aquí convertimos a [cm] para coincidir con HYDRUS. (HYDRUS usa cm.)
%  - Para base horaria, Zr solo cambia al cambio de día (es pieza-constante intra-día).
%  - Se asume que tvec arranca el día de siembra y cubre exactamente L_ini+L_des+L_med+L_fin días.

% ------------------ 0) Comprobaciones y setup ------------------
assert(~isempty(tvec), 'root_depth: tvec no puede estar vacío.');
L = [C.cultivo.etapa.L_ini, C.cultivo.etapa.L_des, ...
     C.cultivo.etapa.L_med, C.cultivo.etapa.L_fin];
Dtot = sum(L);
assert(all(L >= 0) && Dtot > 0, 'Duraciones de etapas inválidas.');

% Punto de referencia diario: día de inicio de simulación (siembra)
day0 = dateshift(tvec(1), 'start', 'day');

% Vector de fechas DIARIAS que cubre todo el ciclo (Dtot días)
days_all = (0:Dtot-1).';                 % 0,1,...,Dtot-1 (columna)
t_daily  = day0 + days(days_all);        % datetime diario

% ------------------ 1) Parámetros de Zr (cm) -------------------
Zmin = C.cultivo.Zr_min * 100;           % m -> cm
Zmax = C.cultivo.Zr_max * 100;           % m -> cm
% Defensa: asegúrate de Zmax>=Zmin
if Zmax < Zmin
    warning('root_depth: Zr_max < Zr_min; se intercambian valores.');
    tmp = Zmax; Zmax = Zmin; Zmin = tmp;
end

% ------------------ 2) Construir Zr diario (Zr_day) -------------
% Índices diarios por etapa (1-based)
i_ini =        1 : L(1);
i_des = (L(1)+1) : (L(1)+L(2));
i_med = (L(1)+L(2)+1) : (L(1)+L(2)+L(3));
i_fin = (L(1)+L(2)+L(3)+1) : Dtot;

% Inicializa todo a Zmin
Zr_day = ones(Dtot,1) * Zmin;

% Desarrollo: crecimiento lineal Zmin -> Zmax a lo largo de L_des días.
% Si L_des==0 (caso raro), salta el crecimiento.
if ~isempty(i_des)
    % linspace con número de puntos = nº de días de la etapa de desarrollo
    Zr_day(i_des) = linspace(Zmin, Zmax, numel(i_des));
end

% Medio y fin: Zmax constante
if ~isempty(i_med), Zr_day(i_med) = Zmax; end
if ~isempty(i_fin), Zr_day(i_fin) = Zmax; end

% ------------------ 3) Expandir a la base temporal de tvec ------
if C.sim.timebase == "hour"
    % Mapea cada timestamp a su "día correspondiente" desde day0.
    % No usamos 'interp1' para evitar conversiones; hacemos un mapeo de índice entero.
    day_of_step = dateshift(tvec, 'start', 'day');     % datetime al inicio del día
    idx = days(day_of_step - day0) + 1;                % 1..Dtot (numérico)
    % Defensa por si tvec excede la ventana (redondeo/cotas)
    idx = round(idx);
    idx(idx < 1)    = 1;
    idx(idx > Dtot) = Dtot;
    Zr = Zr_day(idx);
else
    % Base diaria: asumimos tvec cubre exactamente Dtot días (o lo acotamos)
    if numel(tvec) ~= Dtot
        % Si hay desfase, recorta/replica con seguridad
        warning('root_depth: tvec diario (%d) difiere de Dtot (%d); se ajusta por corte.', numel(tvec), Dtot);
        n = min(numel(tvec), Dtot);
        Zr = Zr_day(1:n);
        if numel(tvec) > Dtot
            Zr = [Zr; repmat(Zr_day(end), numel(tvec)-Dtot, 1)];
        end
    else
        Zr = Zr_day;
    end
end

% (Opcional) garantiza columna
Zr = Zr(:);
Zr_day = Zr_day(:);
end