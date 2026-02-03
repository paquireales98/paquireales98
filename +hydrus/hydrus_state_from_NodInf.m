function [theta_init, conc_init] = hydrus_state_from_NodInf(nod)
% HYDRUS_STATE_FROM_NODINF
%   Extrae el estado final (último time level) desde la estructura
%   devuelta por read_Nod_Inf.m
%
% Entradas:
%   nod : struct con campos .theta, .conc (Nn x Nt), (Nn x Nt x Ns)
%
% Salidas:
%   theta_init : vector Nn x 1   (contenido volumétrico final)
%   conc_init  : matriz Nn x Ns   (concentraciones finales)

    % Último índice temporal
    Nt = size(nod.theta, 2);
    last = Nt;

    % Contenido de agua final
    theta_init = nod.theta(:, last);

    % Concentraciones finales (si existen)
    if ~isempty(nod.conc)
        conc_init = squeeze(nod.conc(:, last, :));  % Nn x Ns
    else
        conc_init = [];
    end
end