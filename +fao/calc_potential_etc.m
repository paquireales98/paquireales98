function [T_pot_mm, E_pot_mm, out] = calc_potential_etc(...
    C, ET0_k, ET0_hourly, Kcb_k, Kcmax_k, Zr_k_m, fc_k)
% CALC_POTENTIAL_ETC  Calcula evapotranspiración POTENCIAL (sin Kr, sin Ks)
%
% VERSIÓN HORARIA: Devuelve vectores de 24 elementos distribuidos según ET0
%
% CORREGIDO según FAO-56 (Capítulo 7):
% - Ecuación 70 (pág. 146): ajuste de fw por sombreado
% - Ecuación 71 (pág. 145): Ke potencial
% - Ecuación 72 (pág. 143): Kc_max
% - Ecuación 75 (pág. 147): few
% - Ecuación 76 (pág. 147): fw para goteo
%
% Este script calcula las demandas potenciales para ATMOSPH.IN de HYDRUS.
% HYDRUS aplicará sus propias reducciones según el contenido de agua.
%
% Entradas:
%   C          : struct de configuración
%   ET0_k      : ET0 del día k [mm/d] - DIARIO (para cálculos FAO-56)
%   ET0_hourly : ET0 horario [mm/h] - vector de 24 elementos
%                Si está vacío o no se proporciona, devuelve distribución uniforme
%   Kcb_k      : Kcb del día k (ya ajustado climáticamente)
%   Kcmax_k    : Kcmax del día k
%   Zr_k_m     : profundidad radicular del día k [m]
%   fc_k       : fracción de cobertura del cultivo [0-1]
%
% Salidas:
%   T_pot_mm : transpiración potencial [mm/h] - VECTOR 24x1
%   E_pot_mm : evaporación potencial [mm/h] - VECTOR 24x1
%   out      : struct con detalles (incluye totales diarios)

% ========================================================================
% VALIDACIÓN DE ENTRADAS
% ========================================================================

% Si no se proporciona ET0_hourly o está vacío, usar distribución uniforme
if nargin < 3 || isempty(ET0_hourly)
    warning('calc_potential_etc: ET0_hourly no proporcionado. Usando distribución uniforme.');
    ET0_hourly = ones(24,1) * ET0_k / 24;
end

% Asegurar que ET0_hourly sea vector columna de 24 elementos
ET0_hourly = ET0_hourly(:);
if length(ET0_hourly) ~= 24
    error('calc_potential_etc: ET0_hourly debe tener 24 elementos (uno por hora)');
end

% ========================================================================
% PASO 1: Calcular fw_riego (fracción mojada del SISTEMA DE RIEGO)
% ========================================================================
% Referencia: Tabla 20 (pág. 148) y Ecuación 76 (pág. 147)

switch C.cultivo.tipo_riego
    case 'aspersion'
        % Aspersión moja toda la superficie
        fw_riego = 1.0;
        metodo_fw_base = 'Aspersión (fw=1.0)';
        
    case 'goteo'
        % Opción A: Ecuación 76 (pág. 147) - Si tienes parámetros del sistema
        if isfield(C.fao, 'n_emis') && isfield(C.fao, 'W_wet') && ...
           isfield(C.fao, 'S_p') && isfield(C.fao, 'S_l')
            % fw = (n_emis × W_wet) / (S_p × S_l)
            n_emis = C.fao.n_emis;  % emisores por planta
            W_wet = C.fao.W_wet;    % diámetro mojado [m]
            S_p = C.fao.S_p;        % espaciamiento en hilera [m]
            S_l = C.fao.S_l;        % espaciamiento entre hileras [m]
            
            fw_riego = (n_emis * W_wet) / (S_p * S_l);
            fw_riego = min(fw_riego, 1.0);  % Físicamente no puede ser > 1
            metodo_fw_base = 'Goteo - Ec. 76 (parámetros sistema)';
        else
            % Opción B: Tabla 20 (pág. 148) - Valores típicos
            % Goteo típico: 0.3 - 0.4
            fw_riego = C.fao.fw_irrig;
            metodo_fw_base = 'Goteo - Tabla 20 (valor típico)';
        end
        
    case 'gravedad'
        % Riego por gravedad/inundación moja toda la superficie
        fw_riego = 1.0;
        metodo_fw_base = 'Gravedad (fw=1.0)';
        
    otherwise
        % Valor configurado por defecto
        fw_riego = C.fao.fw_irrig;
        metodo_fw_base = 'Valor configurado';
end

% ========================================================================
% PASO 2: Ajustar fw por efecto de SOMBREADO (si aplica)
% ========================================================================
% Referencia: Ecuación 70 (pág. 146)
%
% IMPORTANTE: Esta ecuación es una ESTIMACIÓN EMPÍRICA para cuando:
%   - El riego está DEBAJO del follaje (riego_bajo_follaje = true)
%   - Ya hay cobertura vegetal significativa (fc > 0.1)
%   - No tienes datos precisos del efecto del sombreado
%
% La lógica es: cuando el cultivo cubre el suelo, reduce la evaporación
% de la zona mojada, pero parte de esa zona mojada está bajo sombra.

if C.cultivo.riego_bajo_follaje && fc_k > 0.1
    % Ecuación 70 (pág. 146):
    % fw_estimado = fc + (1 - fc) / 2
    fw_sombreado = fc_k + (1 - fc_k) / 2;
    
    % Tomar el MAYOR entre fw_riego y fw_sombreado
    % Porque el sombreado puede aumentar el área efectiva mojada visible
    fw = max(fw_riego, fw_sombreado);
    fw = min(fw, 1.0);  % No puede exceder 1
    
    metodo_fw = sprintf('%s + Ec. 70 (ajuste sombreado)', metodo_fw_base);
else
    % Sin ajuste por sombreado
    fw = fw_riego;
    metodo_fw = metodo_fw_base;
end

% ========================================================================
% PASO 3: Calcular few (fracción expuesta Y mojada)
% ========================================================================
% Referencia: Ecuación 75 (pág. 147)
%
% few = min(1 - fc, fw)
%
% Esta es la fracción del suelo que está:
%   1) EXPUESTA (no cubierta por vegetación): (1 - fc)
%   2) MOJADA por el riego: fw
%
% few es la que realmente puede evaporar, considerando ambos factores.

few = min(1 - fc_k, fw);

% ========================================================================
% PASO 4: Calcular Ke_pot (evaporación potencial)
% ========================================================================
% Referencia: Ecuación 71 (pág. 145)
%
% Para HYDRUS (POTENCIAL, sin Kr):
% Ke = min[(Kc_max - Kcb), few × Kc_max]
%
% Explicación:
%   - (Kc_max - Kcb): límite energético (energía disponible después de T)
%   - few × Kc_max: límite de área (solo la fracción expuesta y mojada)
%   - Se toma el mínimo de ambos

Ke_pot = min(Kcmax_k - Kcb_k, few * Kcmax_k);
Ke_pot = max(Ke_pot, 0);  % No puede ser negativo

% ========================================================================
% PASO 5: Componentes potenciales DIARIOS
% ========================================================================

T_pot_diario_mm = Kcb_k * ET0_k;         % Transpiración potencial [mm/d]
E_pot_diario_mm = Ke_pot * ET0_k;        % Evaporación potencial [mm/d]
ETc_pot_diario_mm = T_pot_diario_mm + E_pot_diario_mm; % ETc total [mm/d]

% ========================================================================
% PASO 6: DISTRIBUCIÓN HORARIA según ET0_hourly
% ========================================================================
% 
% Opción A: Distribución proporcional a ET0 horario
%
% La idea es que T_pot y E_pot siguen el patrón diurno de ET0.
% Si ET0 es máxima a mediodía, T_pot y E_pot también lo serán.
%
% Algoritmo:
%   1. Calcular suma de ET0_hourly para normalizar
%   2. Calcular factor de distribución para cada hora
%   3. Distribuir T_pot y E_pot proporcionalmente

% Suma de ET0 horario (debe ser ≈ ET0_k diario)
ET0_hourly_sum = sum(ET0_hourly);

% Validación: advertir si la suma horaria difiere mucho de la diaria
diff_pct = abs(ET0_hourly_sum - ET0_k) / ET0_k * 100;
if diff_pct > 5
    warning(['calc_potential_etc: Suma de ET0_hourly (%.2f mm) difiere ' ...
             '%.1f%% del ET0_k diario (%.2f mm)'], ...
            ET0_hourly_sum, diff_pct, ET0_k);
end

% Si ET0_hourly_sum es cero (noche completa, caso raro), usar distribución uniforme
if ET0_hourly_sum < 1e-6
    warning('calc_potential_etc: ET0_hourly_sum ≈ 0. Usando distribución uniforme.');
    factor_horario = ones(24,1) / 24;
else
    % Factor de distribución normalizado [0-1], suma = 1
    factor_horario = ET0_hourly / ET0_hourly_sum;
end

% Distribuir T_pot y E_pot horariamente [mm/h]
T_pot_mm = T_pot_diario_mm * factor_horario;  % Vector 24x1
E_pot_mm = E_pot_diario_mm * factor_horario;  % Vector 24x1

% Verificar que las sumas sean correctas
T_pot_sum_check = sum(T_pot_mm);
E_pot_sum_check = sum(E_pot_mm);

assert(abs(T_pot_sum_check - T_pot_diario_mm) < 1e-6, ...
       'Error: suma de T_pot horario (%.4f) ≠ T_pot diario (%.4f)', ...
       T_pot_sum_check, T_pot_diario_mm);
assert(abs(E_pot_sum_check - E_pot_diario_mm) < 1e-6, ...
       'Error: suma de E_pot horario (%.4f) ≠ E_pot diario (%.4f)', ...
       E_pot_sum_check, E_pot_diario_mm);

% ========================================================================
% PASO 7: Salida detallada
% ========================================================================

out = struct();
out.ET0_diario_mm    = ET0_k;              % ET0 diario total [mm/d]
out.ET0_hourly_mm    = ET0_hourly;         % ET0 horario [mm/h] - vector 24x1
out.Kcb_k            = Kcb_k;
out.Kcmax_k          = Kcmax_k;
out.fc_k             = fc_k;
out.fw_riego         = fw_riego;           % fw del sistema de riego (sin ajuste)
out.fw               = fw;                 % fw ajustado (con sombreado si aplica)
out.few              = few;
out.metodo_fw        = metodo_fw;
out.Ke_pot           = Ke_pot;

% Valores diarios (totales)
out.T_pot_diario_mm  = T_pot_diario_mm;    % Suma diaria [mm/d]
out.E_pot_diario_mm  = E_pot_diario_mm;    % Suma diaria [mm/d]
out.ETc_pot_diario_mm = ETc_pot_diario_mm; % Suma diaria [mm/d]

% Vectores horarios (24 elementos)
out.T_pot_hourly_mm  = T_pot_mm;           % Vector 24x1 [mm/h]
out.E_pot_hourly_mm  = E_pot_mm;           % Vector 24x1 [mm/h]
out.ETc_pot_hourly_mm = T_pot_mm + E_pot_mm; % Vector 24x1 [mm/h]

out.Zr_k_m           = Zr_k_m;
out.factor_horario   = factor_horario;     % Factores de distribución [0-1]

% ========================================================================
% PASO 8: Verificaciones de coherencia
% ========================================================================

% Verificar límites físicos
assert(few <= fw, 'Error: few > fw (%.3f > %.3f)', few, fw);
assert(few <= (1 - fc_k + 1e-6), 'Error: few > (1-fc) (%.3f > %.3f)', few, 1-fc_k);
assert(fw <= 1.0, 'Error: fw > 1.0 (%.3f)', fw);
assert(Ke_pot >= 0, 'Error: Ke_pot < 0 (%.3f)', Ke_pot);
assert(E_pot_diario_mm >= 0, 'Error: E_pot < 0 (%.3f)', E_pot_diario_mm);

% Verificar que vectores horarios sean no-negativos
assert(all(T_pot_mm >= 0), 'Error: valores negativos en T_pot_hourly');
assert(all(E_pot_mm >= 0), 'Error: valores negativos en E_pot_hourly');

% ========================================================================
% PASO 9: Mensaje informativo
% ========================================================================

fprintf('  [Potencial FAO-56 - Distribución Horaria]\n');
fprintf('    fw_riego = %.2f (%s)\n', fw_riego, metodo_fw_base);
if fw ~= fw_riego
    fprintf('    fw_ajust = %.2f (con sombreado, fc=%.2f)\n', fw, fc_k);
end
fprintf('    few      = %.2f (fracción expuesta Y mojada)\n', few);
fprintf('    Ke_pot   = %.3f\n', Ke_pot);
fprintf('    \n');
fprintf('    TOTALES DIARIOS:\n');
fprintf('      T_pot  = %.2f mm/d\n', T_pot_diario_mm);
fprintf('      E_pot  = %.2f mm/d\n', E_pot_diario_mm);
fprintf('      ETc_pot = %.2f mm/d (T + E)\n', ETc_pot_diario_mm);
fprintf('    \n');
fprintf('    DISTRIBUCIÓN HORARIA:\n');
fprintf('      ET0_hourly suma = %.2f mm (vs %.2f diario, diff=%.1f%%)\n', ...
        ET0_hourly_sum, ET0_k, diff_pct);
fprintf('      T_pot rango: [%.3f, %.3f] mm/h\n', min(T_pot_mm), max(T_pot_mm));
fprintf('      E_pot rango: [%.3f, %.3f] mm/h\n', min(E_pot_mm), max(E_pot_mm));

end