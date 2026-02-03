function [R_next, Rsl_next, R_hourly, Rsl_hourly, E_actual_h, T_actual_h, DP_hourly] = ...
    Water_Reserve_FAO56(R_prev, Rsl_prev, E_pot_h, T_pot_h, conf, ET0_h, out, Zr_k_m, p_k, Prec_h, I_h,Zr_m,k)
% WATER_RESERVE_FAO56  Balance hídrico FAO-56 en lazo abierto (ORDEN SEMI-IMPLÍCITO)
%
% Calcula la evolución horaria de la Reserva Hídrica (R) y el agotamiento 
% en la capa evaporante (De) usando las ecuaciones de la FAO-56, incluyendo:
%   - Coeficiente de estrés hídrico Ks
%   - Coeficiente de reducción de evaporación Kr
%   - Modelo de drenaje profundo de Raes (1982) adaptado a dominio de Reserva
%
% IMPORTANTE: Usa orden semi-implícito para eliminar desfase temporal
%             (riego se aplica ANTES de calcular Ks/Kr)
%
% ENTRADAS:
%   R_prev    : Reserva inicial en zona radicular [mm]
%   De_prev   : Agotamiento inicial en capa evaporante [mm]
%   E_pot_h   : Evaporación potencial horaria [mm/h] - vector 24x1
%   T_pot_h   : Transpiración potencial horaria [mm/h] - vector 24x1
%   conf      : Struct de configuración
%   ET0_h     : ET0 horario [mm/h] - vector 24x1
%   out       : Struct con fw, few (de calc_potential_etc)
%   Zr_k_m    : Profundidad radicular [m]
%   p_k       : Fracción de agotamiento permitido [-]
%   Prec_h    : Precipitación horaria [mm/h] - vector 24x1
%   I_h       : Riego horario [mm/h] - vector 24x1
%
% SALIDAS:
%   R_next      : Reserva final del día [mm] - escalar
%   De_next     : Agotamiento final en capa evaporante [mm] - escalar
%   R_hourly    : Evolución horaria de R [mm] - vector 24x1
%   De_hourly   : Evolución horaria de De [mm] - vector 24x1
%   E_actual_h  : Evaporación real horaria [mm/h] - vector 24x1
%   T_actual_h  : Transpiración real horaria [mm/h] - vector 24x1
%
% REFERENCIAS:
%   - Allen et al. (1998) FAO-56
%   - Raes (1982) - Modelo de drenaje exponencial
%   - Pacheco & Orihuela (2025) - Formulación en dominio de Reserva

%% ========================================================================
%% SECCIÓN 1: EXTRACCIÓN DE PARÁMETROS
%% ========================================================================

% Parámetros del suelo
theta_s = conf.soil.theta_s;
theta_FC = conf.fao.theta_fc;     % Contenido a capacidad de campo [m³/m³]
theta_WP = conf.fao.theta_wp;     % Contenido en punto de marchitez [m³/m³]
theta_sat = conf.soil.theta_s;    % Contenido a saturación [m³/m³]
tau = conf.soil.tau;              % Parámetro de drenaje de Raes [mm/día]

% Parámetros FAO-56
Ze_m = conf.fao.Ze_m;             % Profundidad capa evaporante [m]
fw = out.fw;                      % Fracción mojada ajustada (con sombreado) [-]
few = out.few;                    % Fracción expuesta y mojada [-]

% Parámetros del cultivo (día actual)
Zr_k = Zr_k_m;                    % Profundidad radicular [m]
if k == 1
    Zr_k_1 = Zr_k;
else
    Zr_k_1 = Zr_m(k-1);
end
delta_Zr = Zr_k - Zr_k_1;
p = p_k;                          % Fracción de agotamiento permitido [-]

% Cálculo de parámetros derivados
TAW = 1000 * (theta_FC - theta_WP) * Zr_k;        % Agua total disponible [mm]
R_RAW = (1 - p) * TAW;                             % Umbral de estrés [mm]
R_max = 1000 * (theta_sat - theta_WP) * Zr_k;    % Reserva máxima [mm]

% debería introducir una reserva extra (reserva debida al crecimiento
% radicular). Cálculo estimado


%delta_R = 1000*(theta(k)-theta_WP)*(Zr(k)-Zr(k-1));

% Capa evaporante
Rsl_max = 1000 * (theta_s - 0.5*theta_WP) * Ze_m;
TEW = 1000 * (theta_FC - 0.5*theta_WP) * Ze_m;   % Agua total evaporable [mm]
REW = conf.fao.REW_mm;                            % Agua fácilmente evaporable [mm]
Rsl_REW = TEW - REW;

% Datos climáticos horarios del día
P_h = Prec_h(:);                  % Precipitación horaria [mm/h]
I_h = I_h(:);                     % Riego horario [mm/h]

% Verificación de riego
if sum(I_h) > 0
    fprintf('    Riego total: %.2f mm en %d horas\n', sum(I_h), sum(I_h > 0));
end

% Validar dimensiones
assert(length(P_h) == 24, 'P_h debe tener 24 elementos');
assert(length(I_h) == 24, 'I_h debe tener 24 elementos');
assert(length(E_pot_h) == 24, 'E_pot_h debe tener 24 elementos');
assert(length(T_pot_h) == 24, 'T_pot_h debe tener 24 elementos');
assert(length(ET0_h) == 24, 'ET0_h debe tener 24 elementos');

%% ========================================================================
%% SECCIÓN 2: INICIALIZACIÓN DE VECTORES
%% ========================================================================

R_hourly = zeros(24, 1);      % Reserva al final de cada hora [mm]
Rsl_hourly = zeros(24, 1);     % Agotamiento capa evaporante [mm]
E_actual_h = zeros(24, 1);    % Evaporación real [mm/h]
T_actual_h = zeros(24, 1);    % Transpiración real [mm/h]
DP_hourly = zeros(24, 1);     % Drenaje profundo [mm/h]
DPsl_hourly = zeros(24, 1);   % Drenaje profundo [mm/h]

% Estados iniciales
R_k = R_prev;
Rsl_k = Rsl_prev;

%% ========================================================================
%% SECCIÓN 3: SIMULACIÓN HORARIA (ORDEN SEMI-IMPLÍCITO)
%% ========================================================================

for h = 1:24
    % ====================================================================
    % PASO 1: APLICAR ENTRADAS DE AGUA (RIEGO + PRECIPITACIÓN)
    % ====================================================================
    % El riego y la lluvia llegan al inicio de la hora
    % Esto permite que Ks/Kr se calculen con el estado actualizado

    if h == 1
        delta_R = R_k*delta_Zr/Zr_k_1; %usar la humedad de capacidad de campo
        R_k = R_k + delta_R; 
    end
    % Limitar por saturación (el exceso se pierde por escorrentía superficial)
    if R_k > R_max
        R_k = R_max;  % Escorrentía implícita
        RO_k = R_k-R_max;   %Escorrentía
    end
    
    % Actualizar capa evaporante con las entradas
    
    Rsl_k = min(Rsl_k, R_max);  % No puede ser mayor a R_max)
    
    % ====================================================================
    % PASO 2: CALCULAR Ks CON RESERVA ACTUALIZADA (DESPUÉS DEL RIEGO)
    % ====================================================================
    entradas = I_h(h) + P_h(h);
    R_k = R_k + entradas;
    if R_k >= R_RAW
        Ks = 1.0;
    else
        Ks = max(R_k / R_RAW, 0);  % No puede ser negativo
    end
    
    % ====================================================================
    % PASO 3: CALCULAR Kr CON De ACTUALIZADO (DESPUÉS DEL RIEGO)
    % ====================================================================
    
    if Rsl_k >= Rsl_REW
        % Etapa 1: evaporación a tasa potencial
        Kr = 1.0;
    elseif Rsl_k < Rsl_REW
        % Etapa 2: evaporación reducida linealmente
        Kr = Rsl_k/TEW;
    else
        % Reserva de agua agotada para evaporación
        Kr = 0.0;
    end
    
    Kr = max(0, min(Kr, 1));  % Limitar entre [0, 1]
    
    % ====================================================================
    % PASO 4: EVAPOTRANSPIRACIÓN REAL
    % ====================================================================
    
    T_actual = Ks * T_pot_h(h);        % Transpiración real [mm/h]
    E_actual = Kr * E_pot_h(h);        % Evaporación real [mm/h]
    
    % Guardar valores
    T_actual_h(h) = T_actual;
    E_actual_h(h) = E_actual;
    
    % ====================================================================
    % PASO 5: DRENAJE PROFUNDO (Modelo de Raes)
    % ====================================================================
    
    if R_k > TAW
        % Numerador del exponente
        exp_num = exp((R_k - TAW) / (1000 * Zr_k)) - 1;
        
        % Denominador del exponente
        exp_den = exp((R_max - TAW) / (1000 * Zr_k)) - 1;
        
        % Protección contra división por cero
        if abs(exp_den) < 1e-10
            DP = 0;
        else
            % Drenaje HORARIO [mm/h]
            % Nota: tau/24 convierte de [mm/día] a [mm/h]
            DP = (tau/24) * (R_max - TAW) * (exp_num / exp_den);
            
            % Limitar: no puede drenar más de lo que excede TAW
            DP = min(DP, R_k - TAW);
        end
    else
        DP = 0;
    end
    
    DP = max(DP, 0);  % Asegurar no negatividad
    DP_hourly(h) = DP;
    
    % ====================================================================
    % PASO 6: APLICAR SALIDAS (ET + DRENAJE)
    % ====================================================================
    salidas = T_actual + E_actual + DP;
    R_k = R_k - salidas;
    
    % Limitar entre [0, R_max]
    R_k = max(0, min(R_k, R_max));
    
    % Guardar estado final de la hora
    R_hourly(h) = R_k;
    

    % ====================================================================
    % PASO 7: DRENAJE de la capa de evaporación (Modelo de Raes)
    % ====================================================================
    
    if Rsl_k > TEW
        % Numerador del exponente
        exp_num = exp((Rsl_k - TEW) / (1000 * Ze_m)) - 1;
        
        % Denominador del exponente
        exp_den = exp((Rsl_max - TEW) / (1000 * Ze_m)) - 1;
        
        % Protección contra división por cero
        if abs(exp_den) < 1e-10
            DP_sl = 0;
        else
            % Drenaje HORARIO [mm/h]
            % Nota: tau/24 convierte de [mm/día] a [mm/h]
            DP_sl = (tau/24) * (Rsl_max - TEW) * (exp_num / exp_den);
            
            % Limitar: no puede drenar más de lo que excede TAW
            DP_sl = min(DP_sl, Rsl_k - TEW);
        end
    else
        DP_sl = 0;
    end
    
    DP_sl = max(DP_sl, 0);  % Asegurar no negatividad
    DPsl_hourly(h) = DP_sl;
    % ====================================================================
    % PASO 8: ACTUALIZAR CAPA EVAPORANTE CON EVAPORACIÓN
    % ====================================================================

    Rsl_k = Rsl_k + P_h(h) + I_h(h) / fw - DP_sl - E_actual / few;
    Rsl_k = max(0, min(Rsl_k, Rsl_max));
    
    % Guardar estado
    Rsl_hourly(h) = Rsl_k;
end

%% ========================================================================
%% SECCIÓN 4: SALIDAS
%% ========================================================================

% Estados finales del día (hora 24)
R_next = R_hourly(24);
Rsl_next = Rsl_hourly(24);

%% ========================================================================
%% SECCIÓN 5: VERIFICACIONES Y MENSAJES
%% ========================================================================

% Verificar coherencia física
assert(R_next >= 0, 'Error: Reserva negativa (%.2f mm)', R_next);
assert(R_next <= R_max + 1e-6, 'Error: Reserva > R_max (%.2f > %.2f)', R_next, R_max);
assert(Rsl_next >= 0, 'Error: De negativo (%.2f mm)', Rsl_next);
assert(Rsl_next <= Rsl_max + 1e-6, 'Error: Rsl > Rsl_max (%.2f > %.2f)', Rsl_next, TEW);

% Totales del día
T_total = sum(T_actual_h);
E_total = sum(E_actual_h);
DP_total = sum(DP_hourly);
DPsl_total = sum(DPsl_hourly);
ETc_total = T_total + E_total;
Entradas_total = sum(P_h) + sum(I_h);

% Mensaje informativo
fprintf('  [Balance FAO-56 - Lazo Abierto - Semi-Implícito]\n');
fprintf('    Entradas  = %.2f mm (P: %.2f + I: %.2f)\n', Entradas_total, sum(P_h), sum(I_h));
fprintf('    R_inicial = %.2f mm\n', R_prev);
fprintf('    R_final   = %.2f mm  (Δ = %+.2f mm)\n', R_next, R_next - R_prev);
fprintf('    T_total   = %.2f mm/día\n', T_total);
fprintf('    E_total   = %.2f mm/día\n', E_total);
fprintf('    ETc_total = %.2f mm/día\n', ETc_total);
fprintf('    DP_total  = %.2f mm/día\n', DP_total);
fprintf('    Balance   = %.2f mm (debe ≈ Δ)\n', Entradas_total - ETc_total - DP_total);
fprintf('    De_final  = %.2f mm  (%.1f%% de TEW)\n', Rsl_next, 100*Rsl_next/TEW);
fprintf('    Ks_prom   = %.3f  (estrés hídrico)\n', mean(T_actual_h ./ (T_pot_h + 1e-10)));
fprintf('    Kr_prom   = %.3f  (reducción evap.)\n', mean(E_actual_h ./ (E_pot_h + 1e-10)));

% Verificación de balance de masa
balance_error = abs((R_next - R_prev) - (Entradas_total - ETc_total - DP_total));
if balance_error > 0.01  % Tolerancia de 0.01 mm
    warning('Error de balance de masa: %.4f mm', balance_error);
end

end