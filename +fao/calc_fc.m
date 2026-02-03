function [fc, Kcb_min] = calc_fc(Kcb, Kcmax, h, soil_condition)
% CALC_FC  Calcula fracción de cobertura efectiva del cultivo
%
% Implementa Ecuación 97 de FAO-56 (pág. 151-152)
%
% Entradas:
%   Kcb            : coeficiente basal del cultivo [-]
%                    (escalar o vector [N x 1])
%   Kcmax          : Kcmax del cultivo [-]
%                    (escalar o vector [N x 1])
%   h              : altura del cultivo [m]
%                    (escalar o vector [N x 1])
%   soil_condition : 'dry' o 'wet' (opcional, por defecto 'dry')
%                    Define Kcb_min
%
% Salidas:
%   fc      : fracción de cobertura efectiva [0-1]
%             (escalar o vector [N x 1])
%   Kcb_min : Kcb mínimo usado en el cálculo

% ---------- 1) Validación de entradas ----------
if nargin < 4 || isempty(soil_condition)
    soil_condition = 'dry';  % Por defecto suelo seco
end

% Asegurar vectores columna
Kcb = Kcb(:);
Kcmax = Kcmax(:);
h = h(:);

% Verificar dimensiones consistentes
N = length(Kcb);
if length(Kcmax) == 1
    Kcmax = Kcmax * ones(N, 1);
elseif length(Kcmax) ~= N
    error('calc_fc: Kcmax debe ser escalar o tener longitud igual a Kcb');
end

if length(h) == 1
    h = h * ones(N, 1);
elseif length(h) ~= N
    error('calc_fc: h debe ser escalar o tener longitud igual a Kcb');
end

% ---------- 2) Definir Kcb_min según condición del suelo ----------
% FAO-56 Tabla 17 (pág. 152)
switch lower(soil_condition)
    case 'wet'
        % Suelo recientemente mojado (riego/lluvia)
        Kcb_min = 0.10;
    case 'dry'
        % Suelo seco (valor estándar)
        Kcb_min = 0.15;
    case 'very_dry'
        % Suelo muy seco
        Kcb_min = 0.20;
    otherwise
        warning('calc_fc: soil_condition no reconocida. Usando "dry"');
        Kcb_min = 0.15;
end

% ---------- 3) Calcular fc según Ecuación 97 ----------
% Inicializar
fc = zeros(N, 1);

for i = 1:N
    % Evitar división por cero
    denom = Kcmax(i) - Kcb_min;
    
    if denom < 1e-6
        % Si Kcmax ≈ Kcb_min, no hay cobertura significativa
        fc(i) = 0;
        continue;
    end
    
    % Ecuación 97 (forma completa con exponente)
    if h(i) > 0
        % Con ajuste por altura (para h > 0.1 m)
        exponent = 1 + 0.5 * h(i);
        fc(i) = ((Kcb(i) - Kcb_min) / denom)^exponent;
    else
        % Sin ajuste (h muy pequeña o cero)
        fc(i) = (Kcb(i) - Kcb_min) / denom;
    end
    
    % Limitar rango [0, 1]
    fc(i) = max(0, min(1, fc(i)));
end

% ---------- 4) Validación de salida ----------
% Durante etapa inicial, fc debe ser ≈ 0
idx_ini = Kcb <= (Kcb_min + 0.05);
if any(idx_ini)
    fc(idx_ini) = max(0, fc(idx_ini));
end

% Durante etapa media, fc debe ser ≈ 1
idx_med = Kcb >= (Kcmax - 0.10);
if any(idx_med)
    fc(idx_med) = min(1, fc(idx_med));
end

end